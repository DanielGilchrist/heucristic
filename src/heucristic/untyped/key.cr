module Heucristic
  module Untyped
    record MissingReturn, identity : String do
      def to_s(io : IO) : Nil
        io << "return " << identity
      end
    end

    record MissingShim, identity : String do
      def to_s(io : IO) : Nil
        io << "shim " << identity
      end
    end

    record UndeclaredIvar, owner : String, name : String do
      def to_s(io : IO) : Nil
        io << "ivar " << owner << ' ' << name
      end
    end

    alias Key = MissingReturn | MissingShim | UndeclaredIvar
  end
end
