require "./binding"
require "./resolution"

module Heucristic
  module Resolve
    class LoopPasses
      LIMIT = 64

      record Key, name : String, loop : UInt64, current : Resolution, locals : Array(Binding)

      def initialize : Nil
        @heads = Hash(Key, Resolution).new
        @depth = 0
        @spent = 0
      end

      def spent? : Bool
        @spent >= LIMIT
      end

      def spend : Nil
        @spent += 1
      end

      def fetch(key : Key, & : -> Resolution) : Resolution
        known = @heads[key]?
        return known if known

        @depth += 1
        head = yield
        @depth -= 1
        @heads[key] = head unless head.is_a?(Unknown) && head.reason.cycle?
        reset if @depth == 0
        head
      end

      private def reset : Nil
        @heads.clear
        @spent = 0
      end
    end
  end
end
