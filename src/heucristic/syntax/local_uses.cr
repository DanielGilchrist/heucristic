require "compiler/crystal/syntax"
require "../document/text"
require "./declaring"
require "./parameter_name"
require "./rescue_name"
require "./variable_use"

module Heucristic
  module Syntax
    class LocalUses < Crystal::Visitor
      private class Binding
        getter uses : Array(VariableUse)

        def initialize : Nil
          @uses = Array(VariableUse).new
        end
      end

      private alias Scope = Hash(String, Binding)

      @scopes : Array(Scope)

      def self.of(
        tree : Crystal::ASTNode,
        text : Document::Text,
        name : String,
        at : Crystal::Location,
      ) : Array(VariableUse)
        finder = new(text, name)
        tree.accept(finder)
        finder.sharing(at)
      end

      def initialize(@text : Document::Text, @name : String) : Nil
        @scopes = [Scope.new]
        @bindings = Array(Binding).new
        @parameters = Hash(Crystal::Location, Crystal::Location).new
      end

      def sharing(at : Crystal::Location) : Array(VariableUse)
        binding = @bindings.find do |candidate|
          candidate.uses.any? { |use| same_place?(use.location, at) }
        end
        return Array(VariableUse).new unless binding

        binding.uses.uniq { |use| {use.location.line_number, use.location.column_number} }
      end

      def visit(node : Crystal::Def) : Bool
        isolated { parameters_and_body(node) }
        false
      end

      def visit(node : Crystal::ProcLiteral) : Bool
        nested { parameters_and_body(node.def) }
        false
      end

      def visit(node : Crystal::ClassDef | Crystal::ModuleDef) : Bool
        node.body.accept(self)
        false
      end

      def visit(node : Crystal::Call) : Bool
        Declaring.each_evaluated(node, &.accept(self))
        Declaring.each_apart(node) { |value| isolated { value.accept(self) } }
        false
      end

      def visit(node : Crystal::EnumDef | Crystal::LibDef | Crystal::Macro) : Bool
        false
      end

      def visit(node : Crystal::Block) : Bool
        nested do
          node.args.each { |argument| declare(argument.name, argument.location) }
          node.unpacks.try &.each_value { |targets| unpack(targets) }
          node.body.accept(self)
        end
        false
      end

      def visit(node : Crystal::Assign) : Bool
        node.value.accept(self)
        target(node.target)
        false
      end

      def visit(node : Crystal::MultiAssign) : Bool
        node.values.each(&.accept(self))
        node.targets.each { |written| target(written) }
        false
      end

      def visit(node : Crystal::OpAssign) : Bool
        node.value.accept(self)
        target(node.target)
        false
      end

      def visit(node : Crystal::TypeDeclaration) : Bool
        node.value.try(&.accept(self))
        target(node.var)
        false
      end

      def visit(node : Crystal::UninitializedVar) : Bool
        target(node.var)
        false
      end

      def visit(node : Crystal::Rescue) : Bool
        node.name.try { |name| use(name, RescueName.location(node, @text), :write) }
        node.body.accept(self)
        false
      end

      def visit(node : Crystal::Var) : Bool
        use(node.name, node.location, :read)
        true
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end

      private def parameters_and_body(node : Crystal::Def) : Nil
        node.args.each do |argument|
          argument.default_value.try(&.accept(self))
          start = argument.location
          written = ParameterName.location(argument, @text)
          @parameters[start] = written if start && written
          declare(argument.name, written)
        end
        {node.double_splat, node.block_arg}.each do |argument|
          declare(argument.name, argument.location) if argument
        end
        node.body.accept(self)
      end

      private def unpack(targets : Crystal::Expressions) : Nil
        targets.expressions.each do |written|
          written = written.exp if written.is_a?(Crystal::Splat)
          declare(written.name, written.location) if written.is_a?(Crystal::Var)
          unpack(written) if written.is_a?(Crystal::Expressions)
        end
      end

      private def target(written : Crystal::ASTNode) : Nil
        written = written.exp if written.is_a?(Crystal::Splat)
        return written.accept(self) unless written.is_a?(Crystal::Var)

        use(written.name, written.location, :write)
      end

      private def declare(name : String, location : Crystal::Location?) : Nil
        return unless name == @name

        @scopes.last[name] = created
        use(name, location, :declaration)
      end

      private def use(name : String, location : Crystal::Location?, access : Access) : Nil
        return unless name == @name && location

        scope = @scopes.reverse_each.find(&.has_key?(name))
        binding = scope ? scope[name] : (@scopes.last[name] = created)
        binding.uses << VariableUse.new(@parameters.fetch(location, location), access)
      end

      private def created : Binding
        Binding.new.tap { |binding| @bindings << binding }
      end

      private def nested(& : ->) : Nil
        @scopes << Scope.new
        yield
        @scopes.pop
      end

      private def isolated(& : ->) : Nil
        outer = @scopes
        @scopes = [Scope.new]
        yield
        @scopes = outer
      end

      private def same_place?(left : Crystal::Location, right : Crystal::Location) : Bool
        left.line_number == right.line_number && left.column_number == right.column_number
      end
    end
  end
end
