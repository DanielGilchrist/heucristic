require "compiler/requires"

module Semantic
  class ScopedYields < Crystal::Visitor
    getter? found = false

    def self.within?(definition : Crystal::Def) : Bool
      visitor = new
      definition.body.accept(visitor)
      visitor.found?
    end

    def visit(node : Crystal::Yield) : Bool
      @found = true if node.scope
      !@found
    end

    def visit(node : Crystal::ASTNode) : Bool
      !@found
    end
  end
end
