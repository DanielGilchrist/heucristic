require "compiler/crystal/syntax"

module Heucristic
  module Syntax
    class SymbolUses < Crystal::Visitor
      getter found : Array(Crystal::Location)

      def self.of(tree : Crystal::ASTNode, underscored : String) : Array(Crystal::Location)
        finder = new(underscored)
        tree.accept(finder)
        finder.found
      end

      def initialize(@underscored : String) : Nil
        @found = Array(Crystal::Location).new
      end

      def visit(node : Crystal::SymbolLiteral) : Bool
        location = node.location
        @found << location if location && node.value.underscore == @underscored
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end
    end
  end
end
