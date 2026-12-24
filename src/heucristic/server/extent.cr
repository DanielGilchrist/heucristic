module Heucristic
  module Server
    record Everywhere do
      def covers?(path : String) : Bool
        true
      end
    end

    record InFile, path : String do
      def covers?(path : String) : Bool
        @path == path
      end
    end

    alias Extent = Everywhere | InFile
  end
end
