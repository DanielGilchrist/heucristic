require "compiler/crystal/syntax"
require "./assign_targets"
require "./declaring"

module Heucristic
  module Syntax
    class ExpansionLocals < Crystal::Visitor
      PREFIX = "__expanded_"

      enum Source
        Value
        DeclaredType
      end

      record Straight,
        target : Crystal::Var,
        source : Source,
        written : Crystal::ASTNode

      record Isolated,
        names : Set(String),
        nested : Set(String),
        assigned : Set(String),
        typed : Array(Straight | Crystal::TypeOf)

      def self.isolate(fragment : Crystal::ASTNode) : Isolated
        statements = fragment.is_a?(Crystal::Expressions) ? fragment.expressions : [fragment]
        straight = Hash(UInt64, Straight).new
        statements.each { |statement| collect_straight(statement, straight) }
        renamer = new(straight)
        fragment.accept(renamer)
        Isolated.new(renamer.names, renamer.nested, renamer.assigned, renamer.typed)
      end

      def self.collect_straight(node : Crystal::ASTNode, into : Hash(UInt64, Straight)) : Nil
        case node
        when Crystal::Expressions
          node.expressions.each { |expression| collect_straight(expression, into) }
        when Crystal::Assign
          collect_straight(node.value, into)
          target = node.target
          return unless target.is_a?(Crystal::Var)

          into[node.object_id] = Straight.new(target, :value, node.value)
        when Crystal::UninitializedVar
          var = node.var
          return unless var.is_a?(Crystal::Var)

          into[node.object_id] = Straight.new(var, :declared_type, node.declared_type)
        when Crystal::TupleLiteral
          node.elements.each { |element| collect_straight(element, into) }
        when Crystal::Call
          obj = node.obj
          collect_straight(obj, into) if obj
          node.args.each { |argument| collect_straight(argument, into) }
        end
      end

      getter names : Set(String)
      getter nested : Set(String)
      getter assigned : Set(String)
      getter typed : Array(Straight | Crystal::TypeOf)

      def initialize(@straight : Hash(UInt64, Straight)) : Nil
        @names = Set(String).new
        @nested = Set(String).new
        @assigned = Set(String).new
        @typed = Array(Straight | Crystal::TypeOf).new
      end

      def visit(node : Crystal::Assign) : Bool
        node.value.accept(self)
        target = node.target
        assign_straight(target, node) if target.is_a?(Crystal::Var)
        false
      end

      def visit(node : Crystal::OpAssign) : Bool
        node.value.accept(self)
        target = node.target
        target.accept(self)
        assign(target, false) if target.is_a?(Crystal::Var)
        false
      end

      def visit(node : Crystal::MultiAssign) : Bool
        node.values.each(&.accept(self))
        AssignTargets.each(node) do |target|
          target.is_a?(Crystal::Var) ? assign(target, false) : target.accept(self)
        end
        false
      end

      def visit(node : Crystal::Out) : Bool
        target = node.exp
        target.is_a?(Crystal::Var) ? assign(target, false) : target.accept(self)
        false
      end

      def visit(node : Crystal::Block) : Bool
        node.args.each { |argument| declare(argument, false) }
        node.body.accept(self)
        false
      end

      def visit(node : Crystal::Rescue) : Bool
        name = node.name
        if name
          @assigned << name
          @names << PREFIX + name
          @nested << PREFIX + name
          node.name = PREFIX + name
        end
        node.body.accept(self)
        false
      end

      def visit(node : Crystal::ProcLiteral) : Bool
        definition = node.def
        definition.args.each do |argument|
          @names << PREFIX + argument.name
          @nested << PREFIX + argument.name
          argument.name = PREFIX + argument.name
        end
        definition.body.accept(self)
        false
      end

      def visit(node : Crystal::UninitializedVar) : Bool
        node.declared_type.accept(self)
        var = node.var
        assign_straight(var, node) if var.is_a?(Crystal::Var)
        false
      end

      def visit(node : Crystal::TypeDeclaration) : Bool
        var = node.var
        assign(var, false) if var.is_a?(Crystal::Var)
        false
      end

      def visit(node : Crystal::Var) : Bool
        renamed = PREFIX + node.name
        node.name = renamed if @names.includes?(renamed)
        false
      end

      def visit(node : Crystal::TypeOf) : Bool
        @typed << node
        true
      end

      def visit(node : Crystal::Def) : Bool
        false
      end

      def visit(node : Crystal::Call) : Bool
        Declaring.each_evaluated(node, &.accept(self))
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end

      private def assign_straight(var : Crystal::Var, node : Crystal::ASTNode) : Nil
        straight = @straight[node.object_id]?
        assign(var, !straight.nil?)
        @typed << straight if straight
      end

      private def assign(var : Crystal::Var, top : Bool) : Nil
        @assigned << var.name.lchop(PREFIX)
        declare(var, top)
      end

      private def declare(var : Crystal::Var, top : Bool) : Nil
        renamed = var.name.starts_with?(PREFIX) ? var.name : PREFIX + var.name
        @names << renamed
        @nested << renamed unless top
        var.name = renamed
      end
    end
  end
end
