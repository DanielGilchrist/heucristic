require "compiler/crystal/syntax"

module Heucristic
  module Syntax
    class SymbolUses < Crystal::Visitor
      getter found : Array(Crystal::SymbolLiteral)

      def self.of(tree : Crystal::ASTNode, underscored : String) : Array(Crystal::SymbolLiteral)
        finder = new(underscored)
        tree.accept(finder)
        finder.found
      end

      def initialize(@underscored : String) : Nil
        @found = Array(Crystal::SymbolLiteral).new
      end

      def visit(node : Crystal::SymbolLiteral) : Bool
        @found << node if node.value.underscore == @underscored
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end
    end
  end
end
