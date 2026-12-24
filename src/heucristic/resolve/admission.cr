module Heucristic
  module Resolve
    enum Admission
      Overload
      Check
      Subtype
      TypeArgument
      Assignment

      def reaches_subtypes? : Bool
        check? || subtype?
      end

      def compares_arguments? : Bool
        !check? && !assignment?
      end
    end
  end
end
