module Heucristic
  module Untyped
    enum Section
      ReturnType
      Shim
      Declaration
      Foreign

      def heading : String
        case self
        in .return_type? then "Your code: add a return type"
        in .shim?
          "Shards and the stdlib: add a shim in shims/ (see README, Project shims)"
        in .declaration? then "Instance variables: declare a type"
        in .foreign?
          "Instance variables in shards or the stdlib: heucristic cannot type these"
        end
      end

      def fixable? : Bool
        !foreign?
      end
    end
  end
end
