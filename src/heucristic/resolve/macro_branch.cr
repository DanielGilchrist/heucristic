require "compiler/crystal/syntax"
require "../syntax/context"

module Heucristic
  module Resolve
    record MacroBranch, source : Crystal::MacroIf, parsed : Crystal::ASTNode do
      def self.within_scope(context : Syntax::Context) : Array(MacroBranch)
        found = Array(MacroBranch).new
        ancestors = context.ancestors
        (context.scope_index || 0).upto(ancestors.size - 2) do |index|
          node = ancestors[index]
          found << new(node, ancestors[index + 1]) if node.is_a?(Crystal::MacroIf)
        end
        found
      end
    end
  end
end
