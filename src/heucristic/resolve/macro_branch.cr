require "compiler/crystal/syntax"

module Heucristic
  module Resolve
    record MacroBranch, source : Crystal::MacroIf, parsed : Crystal::ASTNode do
      def self.around(ancestors : Array(Crystal::ASTNode)) : Array(MacroBranch)
        found = Array(MacroBranch).new
        ancestors.each_cons_pair do |node, child|
          found << new(node, child) if node.is_a?(Crystal::MacroIf)
        end
        found
      end
    end
  end
end
