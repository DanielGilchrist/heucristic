require "compiler/crystal/syntax"
require "../document/span"
require "../document/text"

module Heucristic
  module Server
    class ClassAt < Crystal::Visitor
      getter found : Crystal::ClassDef?

      def self.find(
        tree : Crystal::ASTNode,
        name : Document::Span,
        text : Document::Text,
      ) : Crystal::ClassDef?
        finder = new(name, text)
        tree.accept(finder)
        finder.found
      end

      def initialize(@name : Document::Span, @text : Document::Text) : Nil
      end

      def visit(node : Crystal::ClassDef) : Bool
        location = node.name.location
        span = location ? @text.span_at(location, 1) : nil
        if span && span.start_line == @name.start_line
          @found = node if span.start_character == @name.start_character
        end
        @found.nil?
      end

      def visit(node : Crystal::ASTNode) : Bool
        @found.nil?
      end
    end
  end
end
