require "../crystal_env"
require "../log"

module Heucristic
  module Server
    class SourcePaths
      @paths : Array(String)?

      def initialize : Nil
        @paths = nil
      end

      def paths(root : String) : Array(String)
        @paths ||= found(root)
      end

      private def found(root : String) : Array(String)
        found = CrystalEnv.source_paths(root)
        case found
        in Array(String) then found
        in CrystalEnv::Unavailable
          Log.info("crystal source paths unavailable: #{found.reason}")
          Array(String).new
        end
      end
    end
  end
end
