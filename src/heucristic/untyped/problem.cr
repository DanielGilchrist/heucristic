require "./gap"
require "./section"

module Heucristic
  module Untyped
    module Problem
      extend self

      def of(section : Section, gap : Gap) : String
        fix = gap.fix
        case fix
        in Resolve::Unknown::MissingReturn
          suffix = section.shim? ? ": add a shim in shims/" : ""
          "#{fix.definition.qualified} has no return type#{suffix}"
        in Resolve::Unknown::UndeclaredInstanceVar
          "#{fix.variable.name} in #{fix.variable.owner.name} needs a declared type"
        end
      end
    end
  end
end
