require "lsprotocol"
require "../index/entry"
require "../syntax/access"
require "../syntax/target"
require "./answerer"
require "./extent"
require "./located"
require "./place"
require "./placed_use"
require "./references"

module Heucristic
  module Server
    class Highlights
      alias Kind = LSProtocol::DocumentHighlightKind

      def initialize(@references : References, @answerer : Answerer) : Nil
      end

      def of(
        located : Located,
        entries : Array(Index::Entry),
      ) : Array(LSProtocol::DocumentHighlight)
        variables(located, entries).map do |use|
          LSProtocol::DocumentHighlight.new(range: use.location.range, kind: kind(use.access))
        end + names(located, entries.reject(Index::InstanceVar)).map do |location|
          LSProtocol::DocumentHighlight.new(range: location.range, kind: Kind::Text)
        end
      end

      private def kind(access : Syntax::Access) : Kind
        case access
        in .declaration?, .write? then Kind::Write
        in .read?                 then Kind::Read
        end
      end

      private def variables(
        located : Located,
        entries : Array(Index::Entry),
      ) : Array(PlacedUse)
        target = located.target
        case target
        in Syntax::OnVar
          return @references.of_local(target, located) if entries.empty?

          entries.select(Index::InstanceVar).flat_map do |entry|
            @references.of_instance_var(entry.name, entry.owner, InFile.new(located.path))
          end
        in Syntax::OnInstanceVar
          owner = target.context.owner
          return Array(PlacedUse).new unless owner.is_a?(Index::Identity)

          @references.of_instance_var(target.name, owner, InFile.new(located.path))
        in Syntax::OnDef, Syntax::OnCall, Syntax::OnPath, Syntax::OnLiteral, Syntax::OnAutocast,
           Syntax::OnRequire
          Array(PlacedUse).new
        end
      end

      private def names(
        located : Located,
        entries : Array(Index::Entry),
      ) : Array(LSProtocol::Location)
        found = @references.of_entries(entries, InFile.new(located.path))
        entries.each do |entry|
          next unless entry.path == located.path

          @answerer.locate(entry).try { |location| found << location }
        end
        found.uniq { |location| Place.of(location) }
      end
    end
  end
end
