require "compiler/crystal/syntax"
require "../syntax/assign_targets"
require "../syntax/declaring"
require "./reassignment"

module Heucristic
  module Resolve
    class LocalAssignments < Crystal::Visitor
      getter targets : Array(Crystal::Var)
      getter located : Array(Reassignment)

      def self.locate(body : Crystal::ASTNode, name : String) : Array(Reassignment)
        finder = new(name)
        body.accept(finder)
        finder.located
      end

      def self.assigned_value(node : Crystal::OpAssign) : Crystal::ASTNode
        node.op == "||" || node.op == "&&" ? node.value : node
      end

      def self.first_target(body : Crystal::ASTNode, name : String) : Crystal::Var?
        finder = new(name)
        body.accept(finder)
        finder.targets.first?
      end

      def initialize(@name : String) : Nil
        @targets = Array(Crystal::Var).new
        @located = Array(Reassignment).new
        @path = Array(Crystal::ASTNode).new
      end

      def visit_any(node : Crystal::ASTNode) : Bool
        @path << node
        true
      end

      def end_visit_any(node : Crystal::ASTNode) : Nil
        @path.pop
      end

      def visit(node : Crystal::Assign) : Bool
        target = node.target
        return true unless target.is_a?(Crystal::Var) && target.name == @name

        remember(node.value)
        @targets << target
        true
      end

      def visit(node : Crystal::OpAssign) : Bool
        target = node.target
        return true unless target.is_a?(Crystal::Var) && target.name == @name

        remember(LocalAssignments.assigned_value(node))
        @targets << target
        true
      end

      def visit(node : Crystal::MultiAssign) : Bool
        value = Syntax::AssignTargets.value_of(node, @name)
        return true unless value

        remember(value)
        Syntax::AssignTargets.each(node) do |target|
          @targets << target if target.is_a?(Crystal::Var) && target.name == @name
        end
        true
      end

      def visit(node : Crystal::Call) : Bool
        !Syntax::Declaring.accessor?(node)
      end

      def visit(node : Crystal::Out) : Bool
        written = node.exp
        @targets << written if written.is_a?(Crystal::Var) && written.name == @name
        true
      end

      def visit(node : Crystal::Def | Crystal::LibDef | Crystal::EnumDef) : Bool
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end

      private def remember(value : Crystal::ASTNode) : Nil
        @located << Reassignment.new(value, @path[1..])
      end
    end
  end
end
