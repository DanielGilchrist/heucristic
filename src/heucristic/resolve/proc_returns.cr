require "compiler/crystal/syntax"

module Heucristic
  module Resolve
    class ProcReturns < Crystal::Visitor
      record Found, node : Crystal::Return, path : Array(Crystal::ASTNode)

      getter found : Array(Found)

      def self.in(definition : Crystal::Def) : Array(Found)
        visitor = new
        definition.body.accept(visitor)
        visitor.found
      end

      def initialize : Nil
        @found = Array(Found).new
        @path = Array(Crystal::ASTNode).new
      end

      def visit_any(node : Crystal::ASTNode) : Bool
        @path << node
        true
      end

      def end_visit_any(node : Crystal::ASTNode) : Nil
        @path.pop
      end

      def visit(node : Crystal::Return) : Bool
        @found << Found.new(node, @path.dup)
        true
      end

      def visit(node : Crystal::ProcLiteral | Crystal::Def) : Bool
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end
    end
  end
end
