require "compiler/crystal/syntax"

module Heucristic
  module Syntax
    class PathNodes < Crystal::Visitor
      getter found : Array(Crystal::Path)

      def self.in(node : Crystal::ASTNode) : Array(Crystal::Path)
        finder = new
        node.accept(finder)
        finder.found
      end

      def initialize : Nil
        @found = Array(Crystal::Path).new
      end

      def visit(node : Crystal::Path) : Bool
        @found << node
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end
    end
  end
end
