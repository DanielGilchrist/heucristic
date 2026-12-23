require "compiler/crystal/syntax"
require "./block_use"
require "./macro_effect"
require "./open_types"

module Heucristic
  module Index
    class MacroBody < Crystal::Visitor
      KEYWORDS = %w[
        def fun class struct module enum lib annotation alias include extend macro abstract private
        protected getter property setter class_getter class_property class_setter record delegate
        forward_missing_to method_missing previous_def
      ]
      DECLARING_WORDS = /(?<![\w@.])(?:#{KEYWORDS.join('|')})(?![\w?!])|@\w+\s*[:=]/

      record Traits, effect : MacroEffect, block_use : BlockUse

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
        @open = OpenTypes.new
        @wrapped = false
      end

      def traits : Traits
        Traits.new(@effect, block_use)
      end

      def visit(node : Crystal::MacroLiteral) : Bool
        @effect = MacroEffect::Declaring if node.value.matches?(DECLARING_WORDS)
        @open.read(node.value)
        false
      end

      def visit(node : Crystal::MacroExpression) : Bool
        exp = node.exp
        if splice?(exp)
          @splices += 1
          @wrapped ||= @open.inside_type?
        else
          @effect = MacroEffect::Declaring unless exp.is_a?(Crystal::Var)
          exp.accept(BlockUses.new(@block_name, self))
        end
        false
      end

      def block_used : Nil
        @other_block_uses += 1
        @wrapped ||= @open.inside_type?
      end

      def visit(node : Crystal::Var) : Bool
        @wrapped ||= @open.inside_type? if node.name == @block_name
        false
      end

      def visit(node : Crystal::Yield) : Bool
        @wrapped ||= @open.inside_type?
        true
      end

      def visit(node : Crystal::MacroVar) : Bool
        @effect = MacroEffect::Declaring
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end

      private def block_use : BlockUse
        return BlockUse::Wrapped if @wrapped
        return BlockUse::Rewritten unless @effect.expression? && @splices > 0

        @other_block_uses == 0 ? BlockUse::Spliced : BlockUse::Rewritten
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
