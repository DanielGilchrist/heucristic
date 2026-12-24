require "compiler/crystal/syntax"
require "../syntax/context"

module Heucristic
  module Resolve
    enum CallerPlace
      Outside
      Inside

      def holds?(context : Syntax::Context, definition : Crystal::Def) : Bool
        inside = context.def_node.same?(definition)
        case self
        in .outside? then !inside
        in .inside?  then inside
        end
      end
    end
  end
end
