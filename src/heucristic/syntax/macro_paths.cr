require "compiler/crystal/syntax"
require "../document/region"
require "../document/text"
require "./macro_code"
require "./scoped"
require "./unfolded"
require "./uses"

module Heucristic
  module Syntax
    class MacroPaths < Scoped
      getter found : Array(Uses::PathSite)

      def self.of(
        tree : Crystal::ASTNode,
        text : Document::Text,
        path : String?,
        name : String,
        version : CrystalVersion::Detected,
      ) : Array(Uses::PathSite)
        finder = new(path, version)
        tree.accept(finder)
        found = finder.found
        unfolded = Unfolded.of(tree, text, name)
        return found if unfolded.opened.empty?

        Uses.in(unfolded.tree, path, version).paths.each do |site|
          start = site.path.location
          next unless start

          point = Document::Point.from(start)
          found << site if unfolded.opened.any?(&.includes?(point))
        end
        found
      end

      def initialize(path : String?, version : CrystalVersion::Detected) : Nil
        super
        @found = Array(Uses::PathSite).new
      end

      def visit(
        node : Crystal::Macro | Crystal::MacroIf | Crystal::MacroFor | Crystal::MacroExpression,
      ) : Bool
        MacroCode.paths(node).each do |path|
          @found << Uses::PathSite.new(path, context) if path.location
        end
        false
      end
    end
  end
end
