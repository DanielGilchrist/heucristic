require "compiler/crystal/syntax"

module Heucristic
  module Resolve
    record Tested, cond : Crystal::ASTNode, positive : Bool
    record Endless
    record Yielded

    alias LoopTest = Tested | Endless | Yielded
  end
end
