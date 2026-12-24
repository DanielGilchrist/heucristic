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
require "./references"
require "./rename"
require "./rename_spot"
require "./source_paths"

module Heucristic
  module Server
    class Renaming
      alias Form = RenameSpot::Form

      WORD = /\A\w/

      def initialize(
        @workspace : Index::Workspace,
        @types : Resolve::Types,
        @methods : Resolve::Methods,
        @references : References,
        @answerer : Answerer,
        @sources : SourcePaths,
      ) : Nil
      end

      def of(
        located : Located,
        entries : Array(Index::Entry),
        root : String,
        extent : Extent,
        & : String -> Document::Text?
      ) : Array(RenameSpot) | Rename::Refused
        target = located.target
        case target
        in Syntax::OnLiteral, Syntax::OnRequire, Syntax::OnAutocast
          return Array(RenameSpot).new
        in Syntax::OnInstanceVar
          owner = target.context.owner
          return Array(RenameSpot).new unless owner.is_a?(Index::Identity)

          written = entries.reject { |entry| Index::MacroTarget.generated?(entry.path) }
          refused = refusal(written.empty? ? entries : written, root)
          return refused || variable(target.name, owner, extent)
        in Syntax::OnVar
          return local(target, located, extent) if entries.empty?
        in Syntax::OnDef, Syntax::OnCall, Syntax::OnPath
          nil
        end

        defs = overriding(entries.select(Index::Def))
        others = entries.reject(Index::Def)
        refused = refusal(defs + others, root)
        return refused if refused

        spots = Array(RenameSpot).new
        methods(defs, extent, spots)
        types(others, extent, spots) { |path| yield path }
        others.select(Index::InstanceVar).each do |entry|
          spots.concat(variable(entry.name, entry.owner, extent))
        end
        spots
      end

      private def local(
        target : Syntax::OnVar,
        located : Located,
        extent : Extent,
      ) : Array(RenameSpot) | Rename::Refused
        if Syntax::WellKnown::SelfName.named?(target.name)
          return Rename::Refused.new("self cannot be renamed")
        end

        spots = Array(RenameSpot).new
        @references.of_local(target, located).each do |use|
          spots << RenameSpot.new(use.location, :plain)
        end
        definition = target.context.def_node
        return spots unless definition

        @references.declared_parameters(target, located).each do |declared|
          @references.of_argument(
            definition, located.path, target.name, declared, extent
          ).each { |location| spots << RenameSpot.new(location, :plain) }
        end
        spots
      end

      private def variable(
        name : String,
        owner : Index::Identity,
        extent : Extent,
      ) : Array(RenameSpot)
        form = Form.of_variable(name)
        spots = @references.of_instance_var(name, owner, extent).map do |use|
          RenameSpot.new(use.location, form)
        end
        @references.arguments_of(name, owner, extent).each do |location|
          spots << RenameSpot.new(location, :argument)
        end
        spots
      end

      private def methods(
        defs : Array(Index::Def),
        extent : Extent,
        spots : Array(RenameSpot),
      ) : Nil
        defs.group_by(&.name).each do |name, group|
          form = name.ends_with?('=') ? Form::Setter : Form::Plain
          locations = @references.of_defs(group, extent)
          group.each do |entry|
            next unless extent.covers?(entry.path)

            @answerer.locate(entry).try { |location| locations << location }
          end
          locations.each do |location|
            location = without_equals(location) if form.setter?
            spots << RenameSpot.new(location, form)
          end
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
        entries : Array(Index::Entry),
        extent : Extent,
        spots : Array(RenameSpot),
        & : String -> Document::Text?
      ) : Nil
        named = entries.reject(Index::InstanceVar)
        @references.of_names(named, extent).each do |location|
          spots << RenameSpot.new(location, :constant)
        end
        named.each do |entry|
          next unless extent.covers?(entry.path)

          location = @answerer.locate(entry)
          text = yield entry.path
          next unless location

          spots << RenameSpot.new(text ? last_segment(location, text) : location, :constant)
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

      private def refusal(entries : Array(Index::Entry), root : String) : Rename::Refused?
        entries.each do |entry|
          if Index::MacroTarget.generated?(entry.path)
            return Rename::Refused.new("a macro-generated def cannot be renamed")
          end
          if entry.is_a?(Index::Def)
            if Syntax::WellKnown::Initialize.named?(entry.name) ||
               Syntax::WellKnown::New.named?(entry.name)
              return Rename::Refused.new("a constructor cannot be renamed")
            end
            unless WORD.matches?(entry.name)
              return Rename::Refused.new("an operator cannot be renamed")
            end
          end
          if outside?(entry.path, root)
            return Rename::Refused.new("#{shown(entry)} is declared outside this project")
          end
        end
        nil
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

      private def overriding(defs : Array(Index::Def)) : Array(Index::Def)
        found = defs.dup
        pending = defs.dup
        while (entry = pending.pop?)
          related(entry).each do |other|
            next if found.includes?(other)

            found << other
            pending << other
          end
        end
        found
      end

      private def related(entry : Index::Def) : Array(Index::Def)
        found = Array(Index::Def).new
        owner = entry.owner
        return found unless owner.is_a?(Index::Identity)

        chain = @types.ancestors(owner)
        above = chain.is_a?(Resolve::Unknown) ? Array(Index::Identity).new : chain
        (above + @methods.types_below(owner)).each do |type|
          @workspace.each_named(entry.name, type) do |other|
            next unless other.receiver == entry.receiver

            overlap = other.arity.accepts?(entry.arity.required) ||
                      entry.arity.accepts?(other.arity.required)
            found << other if overlap
          end
        end
        found
      end
    end
  end
end
