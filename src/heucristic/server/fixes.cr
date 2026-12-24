require "levenshtein"
require "../check/finding"
require "../resolve/returned_values"
require "../document/text"
require "../index/body_traits"
require "../index/sites"
require "../resolve/receiver"
require "../resolve/types"
require "../syntax"
require "../syntax/path_nodes"
require "../syntax/type_reader"
require "../syntax/well_known"
require "./class_at"
require "./fix"
require "./reachable"

module Heucristic
  module Server
    class Fixes
      INDENT  = "  "
      CLOSING = "end"
      NAME    = /\A[[:alpha:]_]/

      def initialize(
        @types : Resolve::Types,
        @receiver : Resolve::Receiver,
        @reachable : Reachable,
      ) : Nil
        @values = Resolve::ReturnedValues.new(@receiver)
      end

      def for_findings(findings : Array(Check::Finding), sites : Index::Sites) : Array(Fix)
        fixes = Array(Fix).new
        unimplemented = Array(Check::Finding).new
        findings.each do |finding|
          remedy = finding.remedy
          case remedy
          in Check::NoRemedy     then nil
          in Check::ImplementDef then unimplemented << finding
          in Check::Respell      then respell(finding, remedy).try { |fix| fixes << fix }
          in Check::AddBranches
            add_branches(finding, remedy, sites).try { |fix| fixes << fix }
          end
        end
        unimplemented.group_by(&.span).each_value do |group|
          implement(group, sites).try { |fix| fixes << fix }
        end
        fixes
      end

      def return_type(sites : Index::Sites, line : Int32) : Fix?
        site = sites.defs.find { |found| found.node.name_location.try(&.line_number) == line }
        return unless site

        node = site.node
        return if node.return_type || node.abstract? || Index::BodyTraits.of(node).macro_body
        return if Syntax::WellKnown::Initialize.named?(node.name)

        type = evident(site, sites)
        return unless type

        text = " : #{type}"
        point = after_parameters(node, sites.text, text)
        return unless point

        Rewrite.new("Add return type `#{type}`", Insertion.new(point, text))
      end

      private def respell(finding : Check::Finding, remedy : Check::Respell) : Fix?
        written = remedy.call.name
        return unless written.matches?(NAME)

        assigns = written.ends_with?('=')
        names = @reachable.names(remedy.call, remedy.context).select do |name|
          name.matches?(NAME) && !name.starts_with?("__") && name.ends_with?('=') == assigns
        end
        nearest = Levenshtein.find(written.rchop('='), names.map(&.rchop('=')))
        return unless nearest

        QuickFix.new("Change to `#{nearest}`", Replacement.new(finding.span, nearest), [finding])
      end

      private def add_branches(
        finding : Check::Finding,
        remedy : Check::AddBranches,
        sites : Index::Sites,
      ) : Fix?
        closing = closing_line(remedy.node, sites.text)
        return unless closing

        point, indent = closing
        text = remedy.patterns.join { |pattern| "#{indent}in #{pattern}\n" }
        QuickFix.new("Add the missing branches", Insertion.new(point, text), [finding])
      end

      private def implement(group : Array(Check::Finding), sites : Index::Sites) : Fix?
        stubs = Array(String).new
        node = nil
        group.each do |finding|
          remedy = finding.remedy
          next unless remedy.is_a?(Check::ImplementDef)

          node ||= ClassAt.find(sites.tree, remedy.name_span, sites.text)
          return unless same_defaults?(remedy)

          stubs << stub(remedy)
        end
        return unless node

        closing = closing_line(node, sites.text)
        return unless closing

        point, indent = closing
        inner = indent + INDENT
        written = stubs.uniq!.join("\n") { |head| "#{inner}#{head}\n#{inner}#{CLOSING}\n" }
        written = "\n#{written}" unless node.body.is_a?(Crystal::Nop)
        title = stubs.size == 1 ? "Implement the abstract method" : "Implement the abstract methods"
        QuickFix.new(title, Insertion.new(point, written), group)
      end

      private def same_defaults?(remedy : Check::ImplementDef) : Bool
        here = Resolve::Scope.of(remedy.definition.owner, remedy.definition.path)
        there = Resolve::Scope.of(remedy.type)
        remedy.definition.parameters.compact_map(&.default).all? do |default|
          value = Syntax.parse(default, "")
          next false if value.is_a?(Syntax::Broken)

          Syntax::PathNodes.in(value).all? do |path|
            named = Syntax::Named.new(path.names, path.global?)
            meant = @types.locate_any(named, here)
            !meant.is_a?(Resolve::Unknown) && @types.locate_any(named, there) == meant
          end
        end
      end

      private def stub(remedy : Check::ImplementDef) : String
        definition = remedy.definition
        receiver = Resolve::TypeRef.new(remedy.type, Array(Resolve::Resolution).new)
        arguments = Array(Resolve::Resolution).new
        parameters = @receiver.parameters(definition, receiver, arguments)
        written = definition.return_type
        returned = @receiver.return_type(definition, receiver, arguments)
        String.build do |io|
          io << definition.visibility.to_s.downcase << ' ' unless definition.visibility.public?
          io << Index::Signature.render(nil, definition.name, parameters) do |signature|
            if returned.is_a?(Resolve::Resolved) && !written.is_a?(Syntax::SelfType)
              signature << " : " << returned
            else
              Index::Restrictions.write(signature, written)
            end
          end
          io << " forall " << definition.free_vars.join(", ") unless definition.free_vars.empty?
        end
      end

      private def closing_line(
        node : Crystal::ASTNode,
        text : Document::Text,
      ) : {Document::Point, String}?
        line = node.end_location.try(&.line_number)
        return unless line

        written = text.line?(line - 1)
        return unless written && written.strip == CLOSING

        {Document::Point.new(line, 1), written[0, written.size - written.lstrip.size]}
      end

      private def evident(site : Syntax::Uses::DefSite, sites : Index::Sites) : String?
        members = Array(Resolve::Resolution).new
        @values.of(site, sites).each do |value|
          type = value.type
          return unless type.is_a?(Resolve::Resolved)

          members.concat(Resolve::UnionRef.members_of(type))
        end
        members.reject! { |member| member.is_a?(Resolve::TypeRef) && member.is?(:no_return) }
        joined = Resolve::UnionRef.join(members)
        return unless joined.is_a?(Resolve::Resolved)

        written = spelled(joined)
        written if resolves_to?(written, joined, Resolve::Scope.of(site.context))
      end

      private def spelled(type : Resolve::Resolved) : String
        return type.to_s unless type.is_a?(Resolve::UnionRef) && type.members.size == 2

        others = type.members.reject do |member|
          member.is_a?(Resolve::TypeRef) && member.is?(:nil)
        end
        others.size == 1 ? "#{others[0]}?" : type.to_s
      end

      private def resolves_to?(
        written : String,
        type : Resolve::Resolved,
        scope : Resolve::Scope,
      ) : Bool
        parsed = Syntax.parse("x : #{written}", "")
        return false unless parsed.is_a?(Crystal::TypeDeclaration)

        read = Syntax::TypeReader.read(parsed.declared_type)
        return false unless read.is_a?(Syntax::Type)

        resolved = @types.resolve_lexically(read, scope)
        Resolve::UnionRef.members_of(resolved).to_set == Resolve::UnionRef.members_of(type).to_set
      end

      private def after_parameters(
        node : Crystal::Def,
        text : Document::Text,
        inserted : String,
      ) : Document::Point?
        start = node.location
        finish = node.end_location
        name = node.name_location
        return unless start && finish && name

        from = offset(Document::Point.from(start), text)
        to = offset(Document::Point.from(finish).advance(1), text)
        after = offset(Document::Point.from(name).advance(node.name.size), text)
        return unless from && to && after

        opened = text.source.to_slice[after]? === '('
        candidates = opened ? Array(Int32).new : [after]
        text.source.to_slice[after, to - after].each_with_index do |byte, index|
          candidates << after + index + 1 if byte === ')'
        end
        chosen = candidates.find do |candidate|
          written = text.source.byte_slice(from, candidate - from) + inserted +
                    text.source.byte_slice(candidate, to - candidate)
          same_def?(Syntax.parse(written, ""), node)
        end
        point = chosen ? text.point_at(chosen) : nil
        point.is_a?(Document::Point) ? point : nil
      end

      private def same_def?(parsed : Crystal::ASTNode | Syntax::Broken, node : Crystal::Def) : Bool
        return false unless parsed.is_a?(Crystal::Def) && parsed.return_type

        parsed.name == node.name && parsed.args.map(&.to_s) == node.args.map(&.to_s)
      end

      private def offset(point : Document::Point, text : Document::Text) : Int32?
        position = text.position(point)
        return if position.is_a?(Document::OutOfRange)

        found = text.offset(position)
        found.is_a?(Int32) ? found : nil
      end
    end
  end
end
