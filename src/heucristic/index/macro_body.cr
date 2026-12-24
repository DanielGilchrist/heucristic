require "compiler/crystal/syntax"
require "./block_use"
require "./macro_effect"
require "./nesting"

module Heucristic
  module Index
    class MacroBody < Crystal::Visitor
      KEYWORDS = %w[
        def fun class struct module enum lib annotation alias include extend macro abstract private
        protected getter property setter class_getter class_property class_setter record delegate
        forward_missing_to method_missing previous_def
      ]
      DECLARING_WORDS = /(?<![\w@.])(?:#{KEYWORDS.join('|')})(?![\w?!])|@\w+\s*[:=]/

      LOCAL = /^\s*[a-z_]\w*\s*(?:\|\||&&)?=(?![=~>])/m

      record Traits, effect : MacroEffect, block_use : BlockUse, passes_to : Set(String)

      def self.of(node : Crystal::Macro) : Traits
        visitor = new(node.block_arg.try(&.name))
        node.body.accept(visitor)
        visitor.traits
      end

      getter effect : MacroEffect

      def initialize(@block_name : String?) : Nil
        @effect = MacroEffect::Expression
        @splices = 0
        @other_block_uses = 0
        @nesting = Nesting.new
        @passes_to = Set(String).new
        @wrapped = false
        @moved = false
        @branches = 0
      end

      def traits : Traits
        Traits.new(@effect, block_use, @passes_to)
      end

      def visit(node : Crystal::MacroLiteral) : Bool
        @effect = MacroEffect::Declaring if node.value.matches?(DECLARING_WORDS)
        @moved ||= node.value.matches?(LOCAL)
        @nesting.read(node.value)
        false
      end

      def visit(node : Crystal::MacroExpression) : Bool
        exp = node.exp
        if splice?(exp)
          @splices += 1
          placed
        else
          @effect = MacroEffect::Declaring unless exp.is_a?(Crystal::Var)
          exp.accept(BlockUses.new(@block_name, self))
          hand_over if exp.is_a?(Crystal::Var) && exp.name == @block_name
        end
        @nesting.expression
        false
      end

      def block_used : Nil
        @other_block_uses += 1
        placed
      end

      def visit(node : Crystal::Var) : Bool
        placed if node.name == @block_name
        false
      end

      def visit(node : Crystal::Yield) : Bool
        placed
        true
      end

      def visit(node : Crystal::MacroVar) : Bool
        @effect = MacroEffect::Declaring
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end

      def visit(node : Crystal::MacroIf | Crystal::MacroFor) : Bool
        @branches += 1
        true
      end

      def end_visit(node : Crystal::MacroIf | Crystal::MacroFor) : Nil
        @branches -= 1
      end

      private def placed : Nil
        @moved ||= @branches > 0 || !@nesting.callers.empty?
        @wrapped ||= @nesting.inside_type?
        @passes_to.concat(@nesting.callers)
      end

      private def hand_over : Nil
        @nesting.called_on_line.try { |name| @passes_to << name }
      end

      private def block_use : BlockUse
        return BlockUse::Wrapped if @wrapped
        return BlockUse::Rewritten unless @effect.expression? && @splices > 0

        @other_block_uses == 0 && !@moved ? BlockUse::Spliced : BlockUse::Rewritten
      end

      private def splice?(exp : Crystal::ASTNode) : Bool
        return true if exp.is_a?(Crystal::Yield) && exp.exps.empty?
        return false unless exp.is_a?(Crystal::Call) && exp.name == "body" && exp.args.empty?

        receiver = exp.obj
        receiver.is_a?(Crystal::Var) && receiver.name == @block_name
      end

      class BlockUses < Crystal::Visitor
        def initialize(@block_name : String?, @owner : MacroBody) : Nil
        end

        def visit(node : Crystal::Var) : Bool
          @owner.block_used if node.name == @block_name
          false
        end

        def visit(node : Crystal::Yield) : Bool
          @owner.block_used
          true
        end

        def visit(node : Crystal::ASTNode) : Bool
          true
        end
      end
    end
  end
end
