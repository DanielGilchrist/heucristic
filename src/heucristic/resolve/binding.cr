require "compiler/crystal/syntax"
require "./resolution"

module Heucristic
  module Resolve
    record Binding, name : String, value : Resolution, anchor : Anchor = Unanchored.new do
      record Unanchored
      record AtLoop, node_id : UInt64
      record AtStep, node_id : UInt64

      alias Anchor = Unanchored | AtLoop | AtStep

      def self.at_step(path : Array(Crystal::ASTNode)) : Anchor
        step = path.last?
        step ? AtStep.new(step.object_id) : Unanchored.new
      end

      def position(ancestors : Array(Crystal::ASTNode)) : Int32?
        held = anchor
        case held
        in Unanchored     then nil
        in AtLoop, AtStep then ancestors.rindex(&.object_id.==(held.node_id))
        end
      end

      def heads?(loop : Crystal::ASTNode) : Bool
        held = anchor
        held.is_a?(AtLoop) && held.node_id == loop.object_id
      end
    end
  end
end
