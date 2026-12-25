require "compiler/crystal/syntax"
require "../syntax/assign_targets"
require "../syntax/declaring"
require "./reassignment"
require "./local_assignments"
require "./macro_branch"

module Heucristic
  module Resolve
    class BodyFacts < Crystal::Visitor
      record Scoped, name : String, body : UInt64

      getter? nests : Bool

      def self.of(
        body : Crystal::ASTNode,
        branches : Array(MacroBranch) = Array(MacroBranch).new,
      ) : BodyFacts
        facts = new(branches)
        body.accept(facts)
        facts
      end

      def initialize(@branches : Array(MacroBranch)) : Nil
        @assignments = Hash(String, Array(Crystal::ASTNode)).new
        @reassignments = Hash(String, Array(Reassignment)).new
        @rescues = Hash(String, Crystal::Rescue).new
        @mentioned = Hash(String, Set(UInt64)).new
        @within = Hash(String, Hash(UInt64, Array(Reassignment))).new
        @outside = Hash(Scoped, Bool).new
        @statements = Hash(Scoped, Array(Int32)).new
        @calls = Array(Crystal::Call).new
        @nests = false
        @path = Array(Crystal::ASTNode).new
      end

      def mentioning_in(name : String, block : Crystal::Expressions) : Array(Int32)
        key = Scoped.new(name, block.object_id)
        @statements.fetch(key) { @statements[key] = statements_mentioning(name, block) }
      end

      def defined_outside?(name : String, body : Crystal::ASTNode, & : -> Bool) : Bool
        key = Scoped.new(name, body.object_id)
        @outside.fetch(key) { @outside[key] = yield }
      end

      def calls : Array(Crystal::Call)
        @calls
      end

      def assigned(name : String) : Array(Crystal::ASTNode)
        @assignments[name]? || Array(Crystal::ASTNode).new
      end

      def reassigned(name : String) : Array(Reassignment)
        @reassignments[name]? || Array(Reassignment).new
      end

      def reassigned_within(name : String, statement : Crystal::ASTNode) : Array(Reassignment)
        by_ancestor = @within[name] ||= index_within(name)
        by_ancestor[statement.object_id]? || Array(Reassignment).new
      end

      def rescued(name : String) : Crystal::Rescue?
        @rescues[name]?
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
        remember(target.name, node.value) if target.is_a?(Crystal::Var)
        true
      end

      def visit(node : Crystal::OpAssign) : Bool
        target = node.target
        remember(target.name, LocalAssignments.assigned_value(node)) if target.is_a?(Crystal::Var)
        true
      end

      def visit(node : Crystal::MultiAssign) : Bool
        Syntax::AssignTargets.each(node) do |target|
          next unless target.is_a?(Crystal::Var)

          value = Syntax::AssignTargets.value_of(node, target.name)
          remember(target.name, value) if value
        end
        true
      end

      def visit(node : Crystal::Rescue) : Bool
        name = node.name
        @rescues[name] ||= node if name
        true
      end

      def visit(node : Crystal::Var) : Bool
        containing = @mentioned[node.name] ||= Set(UInt64).new
        @path.each { |ancestor| containing << ancestor.object_id }
        true
      end

      def visit(node : Crystal::Block | Crystal::ProcLiteral) : Bool
        @nests = true
        true
      end

      def visit(node : Crystal::Call) : Bool
        return false if Syntax::Declaring.accessor?(node)

        receiver = node.obj
        @calls << node if receiver.nil? || receiver.is_a?(Crystal::Path)
        true
      end

      def visit(node : Crystal::Def | Crystal::LibDef | Crystal::EnumDef) : Bool
        false
      end

      def visit(node : Crystal::MacroIf) : Bool
        @branches.each { |branch| branch.parsed.accept(self) if branch.source.same?(node) }
        true
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end

      private def remember(name : String, value : Crystal::ASTNode) : Nil
        (@assignments[name] ||= Array(Crystal::ASTNode).new) << value
        (@reassignments[name] ||= Array(Reassignment).new) << Reassignment.new(value, @path[1..])
      end

      private def statements_mentioning(name : String, block : Crystal::Expressions) : Array(Int32)
        indices = Array(Int32).new
        containing = @mentioned[name]?
        return indices unless containing

        block.expressions.each_with_index do |statement, index|
          indices << index if containing.includes?(statement.object_id)
        end
        indices
      end

      private def index_within(name : String) : Hash(UInt64, Array(Reassignment))
        by_ancestor = Hash(UInt64, Array(Reassignment)).new
        reassigned(name).each do |item|
          outermost = item.rebound_at(name) || 0
          (outermost...item.path.size).each do |position|
            ancestor = item.path[position]
            below = Reassignment.new(item.value, item.path[(position + 1)..])
            (by_ancestor[ancestor.object_id] ||= Array(Reassignment).new) << below
          end
        end
        by_ancestor
      end
    end
  end
end
