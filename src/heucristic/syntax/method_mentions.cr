require "compiler/crystal/syntax"

module Heucristic
  module Syntax
    class MethodMentions < Crystal::Visitor
      getter found : Array(Crystal::Location)

      def self.of(tree : Crystal::ASTNode, names : Array(String)) : Array(Crystal::Location)
        finder = new(names)
        tree.accept(finder)
        finder.found
      end

      def initialize(@names : Array(String)) : Nil
        @found = Array(Crystal::Location).new
      end

      def visit(node : Crystal::RespondsTo | Crystal::ProcPointer) : Bool
        location = node.location
        @found << location if location && @names.includes?(node.name)
        true
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end
    end
  end
end
