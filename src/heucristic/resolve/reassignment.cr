require "compiler/crystal/syntax"
require "./block_inputs"

module Heucristic
  module Resolve
    record Reassignment, value : Crystal::ASTNode, path : Array(Crystal::ASTNode) do
      def rebound_at(name : String) : Int32?
        path.rindex { |node| node.is_a?(Crystal::Block) && BlockInputs.binds?(node, name) }
      end
    end
  end
end
