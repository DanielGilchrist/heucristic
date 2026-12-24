require "./point"
require "./region"

module Heucristic
  module Document
    class Grid
      def self.of(source : String) : Grid
        new(source.lines(chomp: false).map(&.chars))
      end

      def initialize(@lines : Array(Array(Char))) : Nil
      end

      def copy : Grid
        Grid.new(@lines.map(&.dup))
      end

      def fill(region : Region, char : Char) : Nil
        each_in(region) { |line, column| line[column] = char unless line[column].in?('\n', '\r') }
      end

      def put(point : Point, char : Char) : Nil
        line = @lines[point.line - 1]?
        line[point.column - 1] = char if line && 1 <= point.column <= line.size
      end

      def restore(region : Region, original : Grid) : Nil
        original.each_in(region) do |line, column, row|
          @lines[row][column] = line[column]
        end
      end

      def to_s(io : IO) : Nil
        @lines.each { |line| line.each { |char| io << char } }
      end

      protected def each_in(region : Region, & : Array(Char), Int32, Int32 ->) : Nil
        (region.first.line..region.last.line).each do |number|
          line = @lines[number - 1]?
          next unless line

          from = number == region.first.line ? region.first.column - 1 : 0
          to = number == region.last.line ? Math.min(region.last.column, line.size) : line.size
          (from...to).each { |column| yield line, column, number - 1 }
        end
      end
    end
  end
end
