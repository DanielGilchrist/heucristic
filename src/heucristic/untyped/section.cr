module Heucristic
  module Untyped
    enum Section
      ReturnType
      Shim
      Declaration
      Foreign

      def heading : String
        case self
        in .return_type? then "Your methods: add a return type"
        in .shim?        then "Shards and stdlib: add a shim in shims/"
        in .declaration? then "Your instance variables: declare a type"
        in .foreign?
          "Instance variables in shards and stdlib: heucristic can't type these"
        end
      end

      def fixable? : Bool
        !foreign?
      end

      def by_owner? : Bool
        declaration? || foreign?
      end
    end
  end
end
