require "../index/entry"
require "../index/macro_target"
require "../index/workspace"
require "../resolve/methods"
require "../resolve/types"
require "../syntax/target"
require "../syntax/well_known"
require "../untyped/roots"
require "./answerer"
require "./clashes"
require "./extent"
require "./located"
require "./member_symbols"
require "./place"
require "./references"
require "./rename"
require "./rename_family"
require "./rename_spot"
require "./source_paths"

module Heucristic
  module Server
    class Renaming
      alias Form = RenameSpot::Form

      record Local, text : Document::Text, spots : Array(RenameSpot)

      record Plan,
        spots : Array(RenameSpot),
        unsure : Array(LSProtocol::Location),
        subject : Local | RenameFamily

      record NothingToRename

      alias Outcome = Plan | NothingToRename | Rename::Refused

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
        @clashes = Clashes.new(@workspace, @references)
      end

      def clash(
        plan : Plan,
        new_name : String,
        & : String -> Document::Text?
      ) : Rename::Refused?
        subject = plan.subject
        case subject
        in Local        then @clashes.local(subject.text, subject.spots, new_name)
        in RenameFamily then @clashes.family(subject, plan.spots, new_name) { |path| yield path }
        end
      end

      def of(
        located : Located,
        entries : Array(Index::Entry),
        root : String,
        extent : Extent,
        & : String -> Document::Text?
      ) : Outcome
        target = located.target
        assigned = nil
        case target
        in Syntax::OnLiteral, Syntax::OnRequire
          return NothingToRename.new
        in Syntax::OnAutocast
          if entries.empty?
            member = @symbols.member_of(target)
            return NothingToRename.new unless member

            entries = [member] of Index::Entry
          end
        in Syntax::OnVar
          if entries.empty?
            assigned = @references.assigned_by(target, located)
            return local(target, located, extent) unless assigned
          end
        in Syntax::OnInstanceVar, Syntax::OnDef, Syntax::OnCall, Syntax::OnPath
          nil
        end

        family = RenameFamily.new(@workspace, @types, @methods, @references)
        entries.each { |entry| family.add(entry) unless unwritten?(entry, target) }
        if target.is_a?(Syntax::OnInstanceVar)
          owner = target.context.owner
          family.add_variable(target.name, owner) if owner.is_a?(Index::Identity)
        end
        if assigned
          owner = target.context.owner
          family.add_variable(assigned, owner) if owner.is_a?(Index::Identity)
        end
        refused = refusal(family, entries, root)
        return refused if refused

        if extent.is_a?(Everywhere)
          join_calls(family)
          refused = refusal(family, entries, root)
          return refused if refused
        end

        spots = Array(RenameSpot).new
        doubtful = Array(LSProtocol::Location).new
        methods(family, extent, spots, doubtful)
        types(family, extent, spots) { |path| yield path }
        family.variables.each { |variable| spots.concat(variable(variable, extent, doubtful)) }
        unsure = unsure(family, extent, root, doubtful)
        symbols(family, extent, root, spots, unsure)
        edited = spots.map { |spot| Place.of(spot.location) }.to_set
        unsure.reject! { |location| edited.includes?(Place.of(location)) }
        spots.empty? ? NothingToRename.new : Plan.new(spots, unsure, family)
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
        doubtful : Array(LSProtocol::Location),
      ) : Array(LSProtocol::Location)
        case extent
        in InFile then Array(LSProtocol::Location).new
        in Everywhere
          roots = Untyped::Roots.new(root, Array(String).new)
          found = @references.untyped_calls(family.defs) { |path| roots.owns?(path) }
          found.concat(@references.macro_arguments(family.defs) { |path| roots.owns?(path) })
          variables = family.variables.map(&.name)
          types = family.types.map(&.identity)
          found.concat(@references.macro_mentions(family.defs, variables, types) do |path|
            roots.owns?(path)
          end)
          found.concat(@references.mentions_of(family.defs) { |path| roots.owns?(path) })
          found.concat(delegates(family, roots)).concat(doubtful).uniq! do |location|
            {location.uri, location.range.start.line, location.range.start.character}
          end
        end
      end

      private def delegates(
        family : RenameFamily,
        roots : Untyped::Roots,
      ) : Array(LSProtocol::Location)
        names = family.defs.map(&.name).uniq!
        names.flat_map { |name| @workspace.named(name) }.compact_map do |entry|
          @answerer.locate(entry) if entry.origin.forwarded? && roots.owns?(entry.path)
        end
      end

      private def join_calls(family : RenameFamily) : Nil
        until (joined = @references.reached_with(family.defs)).empty?
          before = family.defs.size
          joined.each { |entry| family.add(entry) }
          break if family.defs.size == before
        end
      end

      private def local(
        target : Syntax::OnVar,
        located : Located,
        extent : Extent,
      ) : Outcome
        if Syntax::WellKnown::SelfName.named?(target.name)
          return Rename::Refused.new("self cannot be renamed")
        end

        spots = Array(RenameSpot).new
        @references.of_local(target, located).each do |use|
          spots << RenameSpot.new(use.location, :local)
        end
        return NothingToRename.new if spots.empty?

        unsure = @references.local_mentions(target, located)
        subject = Local.new(located.text, spots.dup)
        definition = target.context.def_node
        return Plan.new(spots, unsure, subject) unless definition

        @references.declared_parameters(target, located).each do |declared|
          arguments = @references.of_argument(
            definition, located.path, target.name, declared, extent
          )
          arguments.certain.each { |location| spots << RenameSpot.new(location, :local) }
          unsure.concat(arguments.unsure)
        end
        Plan.new(spots, unsure, subject)
      end

      private def variable(
        variable : RenameFamily::Variable,
        extent : Extent,
        doubtful : Array(LSProtocol::Location),
      ) : Array(RenameSpot)
        form = Form.of_variable(variable.name)
        spots = @references.of_instance_var(variable.name, variable.owner, extent).map do |use|
          RenameSpot.new(use.location, form)
        end
        arguments = @references.arguments_of(variable.name, variable.owner, extent)
        arguments.certain.each { |location| spots << RenameSpot.new(location, :bare) }
        doubtful.concat(arguments.unsure)
        @references.parameter_reads(variable.name, variable.owner, extent).each do |location|
          spots << RenameSpot.new(location, :parameter)
        end
        spots
      end

      private def methods(
        family : RenameFamily,
        extent : Extent,
        spots : Array(RenameSpot),
        doubtful : Array(LSProtocol::Location),
      ) : Nil
        family.defs.group_by(&.name).each do |name, group|
          form = family.form_of(group[0])
          @references.of_defs(group, extent).each do |location|
            location = without_equals(location) if name.ends_with?('=')
            spots << RenameSpot.new(location, form)
          end
          group.each do |entry|
            next unless extent.covers?(entry.path)

            declared(entry, form).try { |spot| spots << spot }
            constructor_arguments(entry, extent, spots, doubtful) if entry.origin.field?
          end
        end
      end

      private def declared(entry : Index::Def, form : Form) : RenameSpot?
        location = @answerer.locate(entry)
        return unless location

        case entry.origin
        in .accessor?, .field? then RenameSpot.new(location, :declaration)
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
        doubtful : Array(LSProtocol::Location),
      ) : Nil
        return if field.name.ends_with?('=')

        builders = Array(Index::Def).new
        CONSTRUCTORS.each do |name|
          @workspace.each_named(name, field.owner) do |entry|
            builders << entry if entry.origin.derived?
          end
        end
        arguments = @references.named_arguments(builders, field.name, extent)
        arguments.certain.each { |location| spots << RenameSpot.new(location, :bare) }
        doubtful.concat(arguments.unsure)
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
        form = family.type_form
        named = Array(Index::Entry).new.concat(family.types)
        @references.of_names(named, extent).each do |location|
          spots << RenameSpot.new(location, form)
        end
        family.types.each do |entry|
          next if Index::MacroTarget.generated?(entry.path)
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

        family.types.each do |entry|
          next unless entry.is_a?(Index::Constant) && unwritten_member?(entry)

          return Rename::Refused.new("#{entry.identity.name} is not written anywhere")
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

      private def unwritten_member?(entry : Index::Constant) : Bool
        owner = entry.identity.parent
        return false unless owner.is_a?(Index::Identity)

        @workspace.namespaces(owner).any? do |namespace|
          namespace.path == entry.path && namespace.name_span == entry.name_span
        end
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
