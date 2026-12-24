require "compiler/crystal/syntax"
require "../document/region"

module Heucristic
  module Syntax
    class MacroRegions < Crystal::Visitor
      record Conditional, region : Document::Region, node : Crystal::ASTNode

      getter found : Array(Conditional)

      def self.of(tree : Crystal::ASTNode) : Array(Conditional)
        finder = new
        tree.accept(finder)
        finder.found
      end

      def initialize : Nil
        @found = Array(Conditional).new
      end

      def visit(node : Crystal::MacroIf | Crystal::MacroFor | Crystal::MacroVerbatim) : Bool
        region = Document::Region.of(node)
        @found << Conditional.new(region, node) if region.is_a?(Document::Region)
        false
      end

      def visit(node : Crystal::Macro) : Bool
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end
    end
  end
end
