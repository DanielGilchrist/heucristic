require "compiler/crystal/syntax"
require "./construction"

module Heucristic
  module Index
    class BodyTraits < Crystal::Visitor
      record Traits,
        with_yield : Bool,
        macro_body : Bool,
        exit_call : String?,
        construction : Construction::Kind

      def self.of(node : Crystal::Def) : Traits
        visitor = new
        node.body.accept(visitor)
        Traits.new(
          visitor.with_yield?,
          visitor.macro_body?,
          exit_call(node.body),
          visitor.construction(node),
        )
      end

      def self.exit_call(body : Crystal::ASTNode) : String?
        last = last_of(body)
        return unless last.is_a?(Crystal::Call) && last.obj.nil? && last.block.nil?

        last.name
      end

      def self.last_of(body : Crystal::ASTNode) : Crystal::ASTNode?
        body.is_a?(Crystal::Expressions) ? body.expressions.last? : body
      end

      getter? returns_early : Bool
      getter? with_yield : Bool
      getter? macro_body : Bool

      def initialize : Nil
        @with_yield = false
        @macro_body = false
        @returns_early = false
      end

      def construction(node : Crystal::Def) : Construction::Kind
        return Construction::Elsewhere.new if returns_early? || macro_body?

        Construction.of(node, BodyTraits.last_of(node.body))
      end

      def visit(node : Crystal::Return) : Bool
        @returns_early = true
        true
      end

      def visit(node : Crystal::Yield) : Bool
        @with_yield = true unless node.scope.nil?
        true
      end

      def visit(node : Crystal::MacroExpression | Crystal::MacroIf | Crystal::MacroFor) : Bool
        @macro_body = true
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end
    end
  end
end
