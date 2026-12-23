require "compiler/crystal/syntax"
require "./assign_targets"
require "./context"
require "./scoped"

module Heucristic
  module Syntax
    record AssignedLocal, node : Crystal::Var, value : Crystal::ASTNode?, context : Context
    record BlockLocal, node : Crystal::Var, context : Context

    alias LocalTarget = AssignedLocal | BlockLocal

    class LocalTargets < Scoped
      getter found : Array(LocalTarget)

      def self.in(
        tree : Crystal::ASTNode,
        lines : Range(Int32, Int32),
        path : String,
        version : CrystalVersion::Detected,
      ) : Array(LocalTarget)
        finder = new(lines, path, version)
        tree.accept(finder)
        finder.found
      end

      def initialize(
        @lines : Range(Int32, Int32),
        path : String,
        version : CrystalVersion::Detected,
      ) : Nil
        super(path, version)
        @found = Array(LocalTarget).new
      end

      def visit(node : Crystal::Var) : Bool
        location = node.location
        return true unless location && @lines.includes?(location.line_number)

        parent = @nodes[-2]?
        case parent
        in Crystal::Assign
          @found << AssignedLocal.new(node, parent.value, context) if parent.target.same?(node)
        in Crystal::MultiAssign
          if parent.targets.any?(&.same?(node))
            value = AssignTargets.value_of(parent, node.name)
            @found << AssignedLocal.new(node, value, context)
          end
        in Crystal::Block
          @found << BlockLocal.new(node, context) if parent.args.any?(&.same?(node))
        in Nil, Crystal::ASTNode then nil
        end
        true
      end
    end
  end
end
