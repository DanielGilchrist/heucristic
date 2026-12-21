require "compiler/crystal/syntax"

module Heucristic
  module Index
    class VariableMention < Crystal::Visitor
      getter? found : Bool = false

      def self.in?(node : Crystal::ASTNode) : Bool
        visitor = new
        node.accept(visitor)
        visitor.found?
      end

      def visit(node : Crystal::Var) : Bool
        @found = true
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        !@found
      end
    end
  end
end
