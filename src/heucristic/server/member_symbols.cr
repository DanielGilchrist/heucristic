require "lsprotocol"
require "../document/region"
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
        spelling = /:"?#{name.split('_').join("_?")}/i
        @workspace.each_sites do |sites|
          next unless extent.covers?(sites.path)
          next unless spelling.matches?(sites.text.source)

          Syntax::SymbolUses.of(sites.tree, name).each do |symbol|
            type = type_at(sites, symbol)
            case type
            in Resolve::TypeRef
              next unless type.identity == member.identity.parent

              placed(sites, symbol).try { |place| found.members << place }
            in Resolve::Unknown
              placed(sites, symbol).try { |place| found.unsure << place }
            in Resolve::UnionRef, Resolve::MetaRef, Resolve::TypeVar, Resolve::ProgramRef, Nil
              nil
            end
          end
        end
        found
      end

      private def type_at(
        sites : Index::Sites,
        symbol : Crystal::SymbolLiteral,
      ) : Resolve::Resolution?
        location = symbol.location
        return unless location

        target = Syntax::Cursor.find(
          sites.tree, Document::Point.from(location), sites.path, @workspace.crystal_version,
          sites.text
        )
        target.is_a?(Syntax::OnAutocast) ? @autocasts.of(target) : nil
      end

      private def placed(
        sites : Index::Sites,
        symbol : Crystal::SymbolLiteral,
      ) : LSProtocol::Location?
        region = Document::Region.of(symbol)
        return if region.is_a?(Document::NoRegion)

        span = sites.text.span(region.first.advance(1), region.last.advance(1))
        return unless span.is_a?(Document::Span)

        LSProtocol::Location.new(
          range: span.to_range, uri: URI.parse(Uri.from_path(sites.path))
        )
      end
    end
  end
end
