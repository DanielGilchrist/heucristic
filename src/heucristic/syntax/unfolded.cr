require "compiler/crystal/syntax"
require "../document/grid"
require "../document/region"
require "../document/text"
require "../syntax"
require "./macro_pieces"
require "./macro_regions"

module Heucristic
  module Syntax
    record Unfolded, tree : Crystal::ASTNode, opened : Array(Document::Region) do
      SEPARATORS = {';', ',', ' '}
      FILLERS    = {'z', 'Z'}

      def self.untouched(tree : Crystal::ASTNode) : Unfolded
        new(tree, Array(Document::Region).new)
      end

      def self.of(tree : Crystal::ASTNode, text : Document::Text, word : String) : Unfolded
        return untouched(tree) unless text.source.includes?("{%")

        wanted = MacroRegions.of(tree).select do |conditional|
          MacroPieces.of(conditional.node).texts.any?(&.includes?(word))
        end
        return untouched(tree) if wanted.empty?

        written = Document::Grid.of(text.source)
        together = written.copy
        wanted.each { |found| open(together, written, found, SEPARATORS[0], FILLERS[0]) }
        parsed = Syntax.parse(together.to_s, "")
        return one_by_one(tree, written, wanted) if parsed.is_a?(Broken)

        new(parsed, wanted.map(&.region))
      end

      private def self.one_by_one(
        tree : Crystal::ASTNode,
        written : Document::Grid,
        wanted : Array(MacroRegions::Conditional),
      ) : Unfolded
        current = untouched(tree)
        grid = written
        wanted.each do |conditional|
          attempt = first_parsed(grid, written, conditional)
          next unless attempt

          grid, parsed = attempt
          current = new(parsed, current.opened + [conditional.region])
        end
        current
      end

      private def self.first_parsed(
        grid : Document::Grid,
        written : Document::Grid,
        conditional : MacroRegions::Conditional,
      ) : {Document::Grid, Crystal::ASTNode}?
        FILLERS.each do |filler|
          SEPARATORS.each do |separator|
            attempt = grid.copy
            open(attempt, written, conditional, separator, filler)
            parsed = Syntax.parse(attempt.to_s, "")
            return {attempt, parsed} unless parsed.is_a?(Broken)
          end
        end
        nil
      end

      private def self.open(
        grid : Document::Grid,
        written : Document::Grid,
        conditional : MacroRegions::Conditional,
        separator : Char,
        filler : Char,
      ) : Nil
        pieces = MacroPieces.of(conditional.node)
        grid.fill(conditional.region, ' ')
        pieces.literals.each { |literal| grid.restore(literal, written) }
        pieces.outputs.each { |output| grid.fill(output, filler) }
        pieces.branches.each { |start| grid.put(start.advance(-1), separator) }
      end
    end
  end
end
