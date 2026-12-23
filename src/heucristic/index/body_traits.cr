require "compiler/crystal/syntax"
require "../syntax/well_known"

module Heucristic
  module Index
    class BodyTraits < Crystal::Visitor
      record Traits,
        with_yield : Bool,
        macro_body : Bool,
        exit_call : String?,
        constructs : Bool

      def self.of(node : Crystal::Def) : Traits
        visitor = new
        node.body.accept(visitor)
        Traits.new(
          visitor.with_yield?,
          visitor.macro_body?,
          exit_call(node.body),
          !visitor.returns_early? && !visitor.macro_body? && constructs?(node),
        )
      end

      def self.exit_call(body : Crystal::ASTNode) : String?
        last = last_of(body)
        return unless last.is_a?(Crystal::Call) && last.obj.nil? && last.block.nil?

        last.name
      end

      def self.constructs?(node : Crystal::Def) : Bool
        return false unless node.receiver && Syntax::WellKnown::New.named?(node.name)

        last = last_of(node.body)
        return false unless last.is_a?(Crystal::Call) && last.block.nil?

        obj = last.obj
        if obj.is_a?(Crystal::Var)
          return Syntax::WellKnown::SelfName.named?(obj.name) &&
            Syntax::WellKnown::New.named?(last.name)
        end

        obj.nil? && (
          Syntax::WellKnown::New.named?(last.name) || Syntax::WellKnown::Super.named?(last.name)
        )
      end

      private def self.last_of(body : Crystal::ASTNode) : Crystal::ASTNode?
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
