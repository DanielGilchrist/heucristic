require "compiler/crystal/syntax"
require "../document/region"

module Heucristic
  module Syntax
    class MacroPieces < Crystal::Visitor
      getter literals : Array(Document::Region)
      getter texts : Array(String)
      getter outputs : Array(Document::Region)
      getter branches : Array(Document::Point)

      def self.of(node : Crystal::ASTNode) : MacroPieces
        new.tap { |pieces| node.accept(pieces) }
      end

      def initialize : Nil
        @literals = Array(Document::Region).new
        @texts = Array(String).new
        @outputs = Array(Document::Region).new
        @branches = Array(Document::Point).new
      end

      def visit(node : Crystal::MacroLiteral) : Bool
        @texts << node.value
        region = Document::Region.of(node)
        @literals << region if region.is_a?(Document::Region)
        false
      end

      def visit(node : Crystal::MacroExpression) : Bool
        region = Document::Region.of(node)
        @outputs << region if node.output? && region.is_a?(Document::Region)
        false
      end

      def visit(node : Crystal::MacroIf) : Bool
        start(node.else).try { |point| @branches << point }
        true
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end

      private def start(node : Crystal::ASTNode) : Document::Point?
        case node
        in Crystal::Nop         then nil
        in Crystal::Expressions then node.expressions.first?.try { |first| start(first) }
        in Crystal::MacroIf     then start(node.then)
        in Crystal::ASTNode     then node.location.try { |location| Document::Point.from(location) }
        end
      end
    end
  end
end
