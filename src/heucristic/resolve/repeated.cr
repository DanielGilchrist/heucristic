require "compiler/crystal/syntax"
require "./loop_test"

module Heucristic
  module Resolve
    record Repeated,
      node : Crystal::ASTNode,
      body : Crystal::ASTNode,
      test : LoopTest,
      within : Array(Crystal::ASTNode) do
      def self.of(loop : Crystal::While, within : Array(Crystal::ASTNode)) : Repeated
        cond = loop.cond
        endless = cond.is_a?(Crystal::BoolLiteral) && cond.value
        new(loop, loop.body, endless ? Endless.new : Tested.new(cond, true), within)
      end

      def self.of(loop : Crystal::Until, within : Array(Crystal::ASTNode)) : Repeated
        new(loop, loop.body, Tested.new(loop.cond, false), within)
      end

      def self.of(block : Crystal::Block, within : Array(Crystal::ASTNode)) : Repeated
        new(block, block.body, Yielded.new, within)
      end
    end
  end
end
