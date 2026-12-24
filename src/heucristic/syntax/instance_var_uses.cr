require "compiler/crystal/syntax"
require "../index/owner"
require "./parameter_name"
require "./scoped"
require "./variable_use"

module Heucristic
  module Syntax
    class InstanceVarUses < Scoped
      record Owned, owner : Index::Identity, use : VariableUse

      getter found : Array(Owned)

      def self.of(
        tree : Crystal::ASTNode,
        path : String?,
        text : Document::Text,
        name : String,
        version : CrystalVersion::Detected,
      ) : Array(Owned)
        finder = new(path, text, name, version)
        tree.accept(finder)
        finder.found
      end

      def initialize(
        path : String?,
        @text : Document::Text,
        @name : String,
        version : CrystalVersion::Detected,
      ) : Nil
        super(path, version)
        @found = Array(Owned).new
        @accesses = Hash(UInt64, Access).new
        @parameters = Hash(Crystal::Location, Crystal::Location).new
      end

      def visit(node : Crystal::Def) : Bool
        node.args.each do |argument|
          start = argument.location
          written = ParameterName.location(argument, @text)
          @parameters[start] = written if start && written
        end
        super
      end

      def visit(node : Crystal::TypeDeclaration | Crystal::UninitializedVar) : Bool
        @accesses[node.var.object_id] = :declaration
        super
      end

      def visit(node : Crystal::Assign | Crystal::OpAssign) : Bool
        @accesses[node.target.object_id] = :write
        super
      end

      def visit(node : Crystal::MultiAssign) : Bool
        node.targets.each do |target|
          target = target.exp if target.is_a?(Crystal::Splat)
          @accesses[target.object_id] = :write
        end
        super
      end

      def visit(node : Crystal::Out) : Bool
        @accesses[node.exp.object_id] = :write
        super
      end

      def visit(node : Crystal::InstanceVar | Crystal::ClassVar) : Bool
        owner = context.owner if node.name == @name
        location = node.location
        if location && owner.is_a?(Index::Identity)
          access = @accesses.fetch(node.object_id, Access::Read)
          @found << Owned.new(owner, VariableUse.new(@parameters.fetch(location, location), access))
        end
        true
      end
    end
  end
end
