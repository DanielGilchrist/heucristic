require "compiler/crystal/syntax"
require "../document/point"

module Heucristic
  module Syntax
    module NameStart
      def self.of(node : Crystal::ASTNode) : Document::Point?
        location = node.location
        return unless location

        opener = node.is_a?(Crystal::SymbolLiteral | Crystal::StringLiteral) ? 1 : 0
        Document::Point.from(location).advance(opener)
      end
    end
  end
end
