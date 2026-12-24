require "compiler/crystal/syntax"
require "../document/point"

module Heucristic
  module Syntax
    class VariablePlaces < Crystal::Visitor
      getter found : Set(Document::Point)

      def self.in(tree : Crystal::ASTNode) : Set(Document::Point)
        finder = new
        tree.accept(finder)
        finder.found
      end

      def initialize : Nil
        @found = Set(Document::Point).new
      end

      def visit(node : Crystal::Var) : Bool
        node.location.try { |location| @found << Document::Point.from(location) }
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end
    end
  end
end
