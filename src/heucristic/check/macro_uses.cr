require "compiler/crystal/syntax"
require "../index/sites"
require "../index/workspace"
require "../index/accessor"
require "../index/synthesized"
require "./declarations"
require "../index/macro_body"
require "../index/macro_call"

module Heucristic
  module Check
    class MacroUses < Crystal::Visitor
      WORD       = /[a-z_]\w*[?!]?/
      ASSIGNMENT = /(?<![=!<>])=(?![=~>])/

      def self.any?(sites : Index::Sites, workspace : Index::Workspace) : Bool
        invoked = sites.calls.any? do |site|
          call = site.call
          receiver = call.obj
          next false unless receiver.nil? || receiver.is_a?(Crystal::Path)
          next false if Index::Accessor.from_name(call.name)
          next false if Index::Synthesized.from_name(call.name)

          macros = Index::MacroCall.fitting(call, workspace)
          next false if macros.empty? || !Index::MacroCall.like?(call, workspace)
          next true if macros.any?(&.effect.declaring?)
          next false if call.args.empty? && Index::MacroCall.splices_block?(call, workspace)
          next true if call.block || call.block_arg

          call.args.any? { |arg| Declarations.within?(arg) } ||
            call.named_args.try(&.any? { |arg| Declarations.within?(arg.value) }) || false
        end
        return true if invoked

        visitor = new(workspace)
        sites.tree.accept(visitor)
        visitor.found?
      end

      getter? found : Bool

      def initialize(@workspace : Index::Workspace) : Nil
        @found = false
        @in_def = false
      end

      def visit(node : Crystal::MacroExpression | Crystal::MacroFor | Crystal::MacroIf) : Bool
        @found = true unless @in_def
        !@found
      end

      def visit(node : Crystal::MacroLiteral) : Bool
        @found = true if node.value.matches?(ASSIGNMENT)
        false
      end

      def visit(node : Crystal::Def) : Bool
        @in_def = true
        !@found
      end

      def end_visit(node : Crystal::Def) : Nil
        @in_def = false
      end

      def visit(node : Crystal::Macro) : Bool
        @found = true if Index::MacroBody.of(node).effect.declaring? || calls_declaring?(node)
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        !@found
      end

      private def calls_declaring?(node : Crystal::Macro) : Bool
        node.body.to_s.scan(WORD).any? do |match|
          @workspace.macros(match[0]).any?(&.effect.declaring?)
        end
      end
    end
  end
end
