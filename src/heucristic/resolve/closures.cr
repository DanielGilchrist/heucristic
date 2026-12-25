require "compiler/crystal/syntax"
require "../syntax/assign_targets"
require "../syntax/declaring"
require "./local_assignments"

module Heucristic
  module Resolve
    class Closures < Crystal::Visitor
      alias Scope = Crystal::Block | Crystal::ProcLiteral

      record Site,
        node : Scope,
        path : Array(Crystal::ASTNode),
        order : Int32

      record Assignment,
        value : Crystal::ASTNode,
        path : Array(Crystal::ASTNode),
        order : Int32

      class Variable
        getter scopes : Array(Site)
        getter? parameter : Bool
        getter assignments : Array(Assignment)
        getter sites : Array(Site)
        getter reads : Array(Array(Crystal::ASTNode))

        def initialize(@scopes : Array(Site), @parameter : Bool) : Nil
          @assignments = Array(Assignment).new
          @sites = Array(Site).new
          @reads = Array(Array(Crystal::ASTNode)).new
          @moved = Array(Assignment).new
        end

        def assign(assignment : Assignment, scopes : Array(Site), looped : Bool) : Nil
          first = @assignments.empty? && !parameter?
          @moved << assignment if looped || (!first && scopes.size != @scopes.size)
          @assignments << assignment
        end

        def touched_in(scopes : Array(Site)) : Nil
          scopes.each(within: @scopes.size..) do |site|
            @sites << site unless @sites.any?(&.node.same?(site.node))
          end
        end

        def read(path : Array(Crystal::ASTNode)) : Nil
          @reads << path
        end

        def always_assigned? : Bool
          return true if parameter?

          first = @assignments.first?
          return true unless first

          first.path.skip(@scopes.last?.try(&.path.size) || 0).none? do |node|
            node.is_a?(Crystal::If) || node.is_a?(Crystal::Unless) || node.is_a?(Crystal::Case) ||
              node.is_a?(Crystal::While) || node.is_a?(Crystal::Until) ||
              node.is_a?(Crystal::And) || node.is_a?(Crystal::Or) ||
              node.is_a?(Crystal::ExceptionHandler)
          end
        end

        def visible_in?(scopes : Array(Site)) : Bool
          return false if scopes.size < @scopes.size

          @scopes.each_with_index.all? { |site, index| site.node.same?(scopes[index].node) }
        end

        def reassigned_around?(site : Site) : Bool
          !@moved.empty? || @assignments.any? { |assignment| assignment.order > site.order }
        end
      end

      def self.of(body : Crystal::ASTNode, parameters : Array(String)) : Closures
        closures = new(parameters)
        body.accept(closures)
        closures
      end

      def initialize(parameters : Array(String)) : Nil
        @variables = Hash(String, Array(Variable)).new
        @scopes = Array(Site).new
        @path = Array(Crystal::ASTNode).new
        @order = 0
        parameters.each { |name| @variables[name] = [Variable.new(Array(Site).new, true)] }
      end

      def variable(name : String, scopes : Array(Crystal::ASTNode)) : Variable?
        @variables[name]?.try &.select do |variable|
          next false if scopes.size < variable.scopes.size

          variable.scopes.each_with_index.all? { |site, index| site.node.same?(scopes[index]) }
        end.max_by?(&.scopes.size)
      end

      def visit_any(node : Crystal::ASTNode) : Bool
        @path << node
        true
      end

      def end_visit_any(node : Crystal::ASTNode) : Nil
        @path.pop
        @scopes.pop if node.is_a?(Crystal::Block) || node.is_a?(Crystal::ProcLiteral)
      end

      def visit(node : Crystal::Block) : Bool
        @scopes << Site.new(node, @path.dup, next_order)
        node.args.each { |argument| introduce(argument.name) }
        node.unpacks.try &.each_value { |targets| introduce(targets) }
        true
      end

      def visit(node : Crystal::ProcLiteral) : Bool
        @scopes << Site.new(node, @path.dup, next_order)
        node.def.args.each { |argument| introduce(argument.name) }
        true
      end

      def visit(node : Crystal::Assign) : Bool
        target = node.target
        assign(target.name, node.value) if target.is_a?(Crystal::Var)
        true
      end

      def visit(node : Crystal::OpAssign) : Bool
        target = node.target
        assign(target.name, LocalAssignments.assigned_value(node)) if target.is_a?(Crystal::Var)
        true
      end

      def visit(node : Crystal::MultiAssign) : Bool
        Syntax::AssignTargets.each(node) do |target|
          next unless target.is_a?(Crystal::Var)

          value = Syntax::AssignTargets.value_of(node, target.name)
          assign(target.name, value) if value
        end
        true
      end

      def visit(node : Crystal::Var) : Bool
        variable = found(node.name)
        return true unless variable

        variable.touched_in(@scopes)
        parent = @path[-2]?
        written = parent.is_a?(Crystal::Assign) && parent.target.same?(node)
        variable.read(@path.dup) unless written
        true
      end

      def visit(node : Crystal::Call) : Bool
        !Syntax::Declaring.accessor?(node)
      end

      def visit(node : Crystal::LibDef | Crystal::EnumDef) : Bool
        false
      end

      def visit(node : Crystal::Def) : Bool
        @path[-2]?.is_a?(Crystal::ProcLiteral)
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end

      private def introduce(targets : Crystal::Expressions) : Nil
        targets.expressions.each do |target|
          introduce(target.name) if target.is_a?(Crystal::Var)
          introduce(target) if target.is_a?(Crystal::Expressions)
        end
      end

      private def introduce(name : String) : Nil
        (@variables[name] ||= Array(Variable).new) << Variable.new(@scopes.dup, true)
      end

      private def assign(name : String, value : Crystal::ASTNode) : Nil
        variable = found(name)
        unless variable
          variable = Variable.new(@scopes.dup, false)
          (@variables[name] ||= Array(Variable).new) << variable
        end
        looped = @path.any? { |node| node.is_a?(Crystal::While) || node.is_a?(Crystal::Until) }
        variable.assign(Assignment.new(value, @path.dup, next_order), @scopes, looped)
      end

      private def found(name : String) : Variable?
        @variables[name]?.try do |variables|
          variables.select(&.visible_in?(@scopes)).max_by?(&.scopes.size)
        end
      end

      private def next_order : Int32
        @order += 1
      end
    end
  end
end
