module Heucristic
  module Untyped
    module Counted
      extend self

      def of(amount : Int32, one : String, many : String) : String
        "#{amount} #{amount == 1 ? one : many}"
      end
    end
  end
end
