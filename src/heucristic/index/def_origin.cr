module Heucristic
  module Index
    enum DefOrigin
      Written
      Accessor
      Field
      EnumPredicate
      Forwarded
      Derived
      External

      def property? : Bool
        case self
        in .accessor?, .field?                                             then true
        in .written?, .enum_predicate?, .forwarded?, .derived?, .external? then false
        end
      end
    end
  end
end
