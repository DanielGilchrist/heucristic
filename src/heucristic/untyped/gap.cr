require "../resolve/resolution"
require "./key"
require "./place"
require "./roots"
require "./section"
require "./site"

module Heucristic
  module Untyped
    record Gap, fix : Fixable, sites : Array(Site) do
      alias Fixable = Resolve::Unknown::MissingReturn | Resolve::Unknown::UndeclaredInstanceVar

      def section(roots : Roots) : Section
        owned = roots.owns?(place.path)
        case fix
        in Resolve::Unknown::MissingReturn then owned ? Section::ReturnType : Section::Shim
        in Resolve::Unknown::UndeclaredInstanceVar
          owned ? Section::Declaration : Section::Foreign
        end
      end

      def key(roots : Roots) : Key
        current = fix
        case current
        in Resolve::Unknown::MissingReturn
          identity = current.definition.identity
          roots.owns?(place.path) ? MissingReturn.new(identity) : MissingShim.new(identity)
        in Resolve::Unknown::UndeclaredInstanceVar
          UndeclaredIvar.new(current.variable.owner.name, current.variable.name)
        end
      end

      def label : String
        current = fix
        case current
        in Resolve::Unknown::MissingReturn         then current.definition.identity
        in Resolve::Unknown::UndeclaredInstanceVar then current.variable.name
        end
      end

      def owner : Index::Owner
        current = fix
        case current
        in Resolve::Unknown::MissingReturn         then current.definition.owner
        in Resolve::Unknown::UndeclaredInstanceVar then current.variable.owner
        end
      end

      def calls : Int32
        sites.size
      end

      def ordered_sites : Array(Site)
        sites.sort_by { |site| {site.path, site.line, site.column} }
      end

      def place : Place
        current = fix
        case current
        in Resolve::Unknown::MissingReturn
          at(current.definition.path, current.definition.name_span)
        in Resolve::Unknown::UndeclaredInstanceVar
          at(current.variable.path, current.variable.name_span)
        end
      end

      private def at(path : String, span : Document::Span) : Place
        Place.new(path, span.start_line.to_i + 1, span.start_character.to_i + 1)
      end
    end
  end
end
