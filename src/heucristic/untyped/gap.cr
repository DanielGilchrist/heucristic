require "../resolve/resolution"
require "./place"
require "./section"
require "./site"

module Heucristic
  module Untyped
    record Gap, fix : Fixable, sites : Array(Site) do
      alias Fixable = Resolve::Unknown::MissingReturn | Resolve::Unknown::UndeclaredInstanceVar

      def section(root : String) : Section
        owned = owned?(root)
        case fix
        in Resolve::Unknown::MissingReturn then owned ? Section::ReturnType : Section::Shim
        in Resolve::Unknown::UndeclaredInstanceVar
          owned ? Section::Declaration : Section::Foreign
        end
      end

      def label : String
        case (current = fix)
        in Resolve::Unknown::MissingReturn then current.definition.identity
        in Resolve::Unknown::UndeclaredInstanceVar
          "#{current.variable.name} in #{current.variable.owner}"
        end
      end

      def place : Place
        case (current = fix)
        in Resolve::Unknown::MissingReturn
          Place.new(current.definition.path, current.definition.name_span.start_line.to_i + 1)
        in Resolve::Unknown::UndeclaredInstanceVar
          Place.new(current.variable.path, current.variable.name_span.start_line.to_i + 1)
        end
      end

      private def owned?(root : String) : Bool
        path = place.path
        path.starts_with?(root + "/") && !path.starts_with?(File.join(root, "lib") + "/")
      end
    end
  end
end
