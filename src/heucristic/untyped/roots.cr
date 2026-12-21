require "./outside"

module Heucristic
  module Untyped
    record Roots, project : String, libraries : Array(String) do
      def shown(path : String) : String
        base = ([project] + libraries).find { |root| inside?(root, path) }
        base ? path[(base.size + 1)..] : path
      end

      def openable(path : String) : String
        inside?(project, path) ? path[(project.size + 1)..] : path
      end

      def in_project(path : String) : String | Outside
        inside?(project, path) ? path[(project.size + 1)..] : Outside.new(path)
      end

      def holds?(path : String) : Bool
        inside?(project, path)
      end

      def owns?(path : String) : Bool
        inside?(project, path) && !inside?(File.join(project, "lib"), path)
      end

      def surveys?(path : String) : Bool
        inside?(File.join(project, "src"), path)
      end

      private def inside?(root : String, path : String) : Bool
        path.starts_with?(root + "/")
      end
    end
  end
end
