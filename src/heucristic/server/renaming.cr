require "../index/entry"
require "../index/macro_target"
require "../index/workspace"
require "../resolve/methods"
require "../resolve/types"
require "../syntax/target"
require "../syntax/well_known"
require "../untyped/roots"
require "./answerer"
require "./extent"
require "./located"
require "./member_symbols"
require "./references"
require "./rename"
require "./rename_family"
require "./rename_spot"
require "./source_paths"

module Heucristic
  module Server
    class Renaming
      alias Form = RenameSpot::Form

      record Plan, spots : Array(RenameSpot), unsure : Array(LSProtocol::Location) do
        def self.certain(spots : Array(RenameSpot)) : Plan
          new(spots, Array(LSProtocol::Location).new)
        end
      end

      WORD         = /\A\w/
      CONSTRUCTORS = {"initialize", "copy_with"}

      def initialize(
        @workspace : Index::Workspace,
        @types : Resolve::Types,
        @methods : Resolve::Methods,
        @references : References,
        @answerer : Answerer,
        @sources : SourcePaths,
        @symbols : MemberSymbols,
      ) : Nil
      end

      def of(
        located : Located,
        entries : Array(Index::Entry),
        root : String,
        extent : Extent,
        & : String -> Document::Text?
      ) : Plan | Rename::Refused
        target = located.target
        case target
        in Syntax::OnLiteral, Syntax::OnRequire
          return Plan.certain(Array(RenameSpot).new)
        in Syntax::OnAutocast
          if entries.empty?
            member = @symbols.member_of(target)
            return Plan.certain(Array(RenameSpot).new) unless member

            entries = [member] of Index::Entry
          end
        in Syntax::OnVar
          return local(target, located, extent) if entries.empty?
        in Syntax::OnInstanceVar, Syntax::OnDef, Syntax::OnCall, Syntax::OnPath
          nil
        end

        family = RenameFamily.new(@workspace, @types, @methods, @references)
        entries.each { |entry| family.add(entry) unless unwritten?(entry, target) }
        if target.is_a?(Syntax::OnInstanceVar)
          owner = target.context.owner
          family.add_variable(target.name, owner) if owner.is_a?(Index::Identity)
        end
        refused = refusal(family, entries, root)
        return refused if refused

        spots = Array(RenameSpot).new
        methods(family, extent, spots)
        types(family, extent, spots) { |path| yield path }
        family.variables.each { |variable| spots.concat(variable(variable, extent)) }
        unsure = unsure(family, extent, root)
        symbols(family, extent, root, spots, unsure)
        Plan.new(spots, unsure)
      end

      private def unwritten?(entry : Index::Entry, target : Syntax::Target) : Bool
        target.is_a?(Syntax::OnInstanceVar) && Index::MacroTarget.generated?(entry.path)
      end

      private def symbols(
        family : RenameFamily,
        extent : Extent,
        root : String,
        spots : Array(RenameSpot),
        unsure : Array(LSProtocol::Location),
      ) : Nil
        return unless family.defs.any?(&.origin.enum_predicate?)

        roots = Untyped::Roots.new(root, Array(String).new)
        family.types.select(Index::Constant).each do |member|
          found = @symbols.of(member, extent)
          found.members.each { |location| spots << RenameSpot.new(location, :symbol) }
          found.unsure.each do |location|
            path = Uri.to_path(location.uri.to_s)
            unsure << location if path.is_a?(String) && roots.owns?(path)
          end
        end
      end

      private def unsure(
        family : RenameFamily,
        extent : Extent,
        root : String,
      ) : Array(LSProtocol::Location)
        case extent
        in InFile then Array(LSProtocol::Location).new
        in Everywhere
          roots = Untyped::Roots.new(root, Array(String).new)
          @references.untyped_calls(family.defs) { |path| roots.owns?(path) }
        end
      end

      private def local(
        target : Syntax::OnVar,
        located : Located,
        extent : Extent,
      ) : Plan | Rename::Refused
        if Syntax::WellKnown::SelfName.named?(target.name)
          return Rename::Refused.new("self cannot be renamed")
        end

        spots = Array(RenameSpot).new
        @references.of_local(target, located).each do |use|
          spots << RenameSpot.new(use.location, :local)
        end
        definition = target.context.def_node
        return Plan.certain(spots) unless definition

        @references.declared_parameters(target, located).each do |declared|
          @references.of_argument(
            definition, located.path, target.name, declared, extent
          ).each { |location| spots << RenameSpot.new(location, :local) }
        end
        Plan.certain(spots)
      end

      private def variable(
        variable : RenameFamily::Variable,
        extent : Extent,
      ) : Array(RenameSpot)
        form = Form.of_variable(variable.name)
        spots = @references.of_instance_var(variable.name, variable.owner, extent).map do |use|
          RenameSpot.new(use.location, form)
        end
        @references.arguments_of(variable.name, variable.owner, extent).each do |location|
          spots << RenameSpot.new(location, :bare)
        end
        spots
      end

      private def methods(
        family : RenameFamily,
        extent : Extent,
        spots : Array(RenameSpot),
      ) : Nil
        family.defs.group_by(&.name).each do |name, group|
          form = spelled(name, group[0], family)
          @references.of_defs(group, extent).each do |location|
            location = without_equals(location) if name.ends_with?('=')
            spots << RenameSpot.new(location, form)
          end
          group.each do |entry|
            next unless extent.covers?(entry.path)

            declared(entry, form).try { |spot| spots << spot }
            constructor_arguments(entry, extent, spots) if entry.origin.field?
          end
        end
      end

      private def spelled(name : String, entry : Index::Def, family : RenameFamily) : Form
        return Form::Predicate if entry.origin.enum_predicate?
        return Form::Bare if name.ends_with?('=')
        return Form::Plain unless family.property?

        name.ends_with?('?') ? Form::Query : Form::Bare
      end

      private def declared(entry : Index::Def, form : Form) : RenameSpot?
        location = @answerer.locate(entry)
        return unless location

        case entry.origin
        in .accessor?, .field? then RenameSpot.new(location, :bare)
        in .written?
          location = without_equals(location) if entry.name.ends_with?('=')
          RenameSpot.new(location, form)
        in .enum_predicate?, .forwarded?, .derived?, .external? then nil
        end
      end

      private def constructor_arguments(
        field : Index::Def,
        extent : Extent,
        spots : Array(RenameSpot),
      ) : Nil
        return if field.name.ends_with?('=')

        builders = Array(Index::Def).new
        CONSTRUCTORS.each do |name|
          @workspace.each_named(name, field.owner) do |entry|
            builders << entry if entry.origin.derived?
          end
        end
        @references.named_arguments(builders, field.name, extent).each do |location|
          spots << RenameSpot.new(location, :bare)
        end
      end

      private def without_equals(location : LSProtocol::Location) : LSProtocol::Location
        range = location.range
        finish = LSProtocol::Position.new(
          line: range.end.line, character: range.end.character - 1
        )
        trimmed = LSProtocol::Range.new(start: range.start, end: finish)
        LSProtocol::Location.new(range: trimmed, uri: location.uri)
      end

      private def types(
        family : RenameFamily,
        extent : Extent,
        spots : Array(RenameSpot),
        & : String -> Document::Text?
      ) : Nil
        form = family.defs.any?(&.origin.enum_predicate?) ? Form::Member : Form::Constant
        family.types.each do |entry|
          @references.of_names([entry] of Index::Entry, extent).each do |location|
            spots << RenameSpot.new(location, form)
          end
          next unless extent.covers?(entry.path)

          location = @answerer.locate(entry)
          text = yield entry.path
          next unless location

          spots << RenameSpot.new(text ? last_segment(location, text) : location, form)
        end
      end

      private def last_segment(
        location : LSProtocol::Location,
        text : Document::Text,
      ) : LSProtocol::Location
        range = location.range
        from = text.offset(range.start)
        to = text.offset(range.end)
        return location if from.is_a?(Document::OutOfRange) || to.is_a?(Document::OutOfRange)

        written = text.source.byte_slice(from, to - from)
        separator = written.rindex("::")
        return location unless separator

        start = LSProtocol::Position.new(
          line: range.start.line, character: range.start.character + separator + 2
        )
        LSProtocol::Location.new(
          range: LSProtocol::Range.new(start: start, end: range.end), uri: location.uri
        )
      end

      private def refusal(
        family : RenameFamily,
        entries : Array(Index::Entry),
        root : String,
      ) : Rename::Refused?
        unless entries.empty? || entries.any? { |entry| !Index::MacroTarget.generated?(entry.path) }
          return Rename::Refused.new("a macro-generated def cannot be renamed")
        end

        family.defs.each do |entry|
          refused = refusal_of(entry)
          return refused if refused
        end
        (family.defs + family.types + entries).each do |entry|
          next unless outside?(entry.path, root)

          return Rename::Refused.new("#{shown(entry)} is declared outside this project")
        end
        nil
      end

      private def refusal_of(entry : Index::Def) : Rename::Refused?
        if Index::MacroTarget.generated?(entry.path)
          return Rename::Refused.new("a macro-generated def cannot be renamed")
        end
        if Syntax::WellKnown::Initialize.named?(entry.name) ||
           Syntax::WellKnown::New.named?(entry.name)
          return Rename::Refused.new("a constructor cannot be renamed")
        end
        return Rename::Refused.new("an operator cannot be renamed") unless WORD.matches?(entry.name)

        case entry.origin
        in .written?, .accessor?, .field?, .enum_predicate? then nil
        in .forwarded?
          Rename::Refused.new("#{entry.name} is delegated to #{entry.forwards_to}")
        in .derived?
          Rename::Refused.new("a macro-generated def cannot be renamed")
        in .external?
          Rename::Refused.new("a C function cannot be renamed")
        end
      end

      private def shown(entry : Index::Entry) : String
        case entry
        in Index::Def
          entry.qualified
        in Index::Namespace, Index::Alias, Index::Constant
          entry.identity.name
        in Index::InstanceVar
          entry.name
        end
      end

      private def outside?(path : String, root : String) : Bool
        return false if Untyped::Roots.new(root, Array(String).new).owns?(path)

        @sources.paths(root).any? do |source|
          path.starts_with?("#{File.expand_path(source, root)}/")
        end
      end
    end
  end
end
