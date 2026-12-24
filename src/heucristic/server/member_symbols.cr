require "lsprotocol"
require "../index/constant"
require "../index/workspace"
require "../resolve/autocasts"
require "../syntax/cursor"
require "../syntax/symbol_uses"
require "../syntax/target"
require "./extent"
require "./uri"

module Heucristic
  module Server
    class MemberSymbols
      record Found, members : Array(LSProtocol::Location), unsure : Array(LSProtocol::Location)

      def initialize(@workspace : Index::Workspace, @autocasts : Resolve::Autocasts) : Nil
      end

      def member_of(target : Syntax::OnAutocast) : Index::Constant?
        node = target.node
        return unless node.is_a?(Crystal::SymbolLiteral)

        type = @autocasts.of(target)
        return unless type.is_a?(Resolve::TypeRef)

        name = node.value.underscore
        @workspace.constants_of(type.identity).find(&.identity.last.underscore.==(name))
      end

      def of(member : Index::Constant, extent : Extent) : Found
        found = Found.new(Array(LSProtocol::Location).new, Array(LSProtocol::Location).new)
        name = member.identity.last.underscore
        spellings = {":#{name}", ":#{member.identity.last}"}
        @workspace.each_sites do |sites|
          next unless extent.covers?(sites.path)
          next unless spellings.any? { |spelling| sites.text.source.includes?(spelling) }

          Syntax::SymbolUses.of(sites.tree, name).each do |location|
            type = type_at(sites, location)
            case type
            in Resolve::TypeRef
              next unless type.identity == member.identity.parent

              placed(sites, location, name).try { |place| found.members << place }
            in Resolve::Unknown
              placed(sites, location, name).try { |place| found.unsure << place }
            in Resolve::UnionRef, Resolve::MetaRef, Resolve::TypeVar, Resolve::ProgramRef, Nil
              nil
            end
          end
        end
        found
      end

      private def type_at(sites : Index::Sites, location : Crystal::Location) : Resolve::Resolution?
        target = Syntax::Cursor.find(
          sites.tree, Document::Point.from(location), sites.path, @workspace.crystal_version,
          sites.text
        )
        target.is_a?(Syntax::OnAutocast) ? @autocasts.of(target) : nil
      end

      private def placed(
        sites : Index::Sites,
        location : Crystal::Location,
        name : String,
      ) : LSProtocol::Location?
        start = Document::Point.from(location).advance(1)
        span = sites.text.span(start, start.advance(name.size))
        return unless span.is_a?(Document::Span)

        LSProtocol::Location.new(
          range: span.to_range, uri: URI.parse(Uri.from_path(sites.path))
        )
      end
    end
  end
end
