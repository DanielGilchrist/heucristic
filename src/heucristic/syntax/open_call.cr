require "compiler/crystal/syntax"
require "../document/point"
require "./context"
require "./no_open_call"
require "./scoped"
require "./slot"
require "./target"

module Heucristic
  module Syntax
    record OpenCall, node : Crystal::Call, context : Context, slot : Slot do
      def self.find(
        tree : Crystal::ASTNode,
        point : Document::Point,
        path : String,
        version : CrystalVersion::Detected,
      ) : OpenCall | NoOpenCall
        finder = Finder.new(point, path, version)
        tree.accept(finder)
        finder.found
      end

      class Finder < Scoped
        getter found : OpenCall | NoOpenCall

        def initialize(
          @point : Document::Point,
          path : String,
          version : CrystalVersion::Detected,
        ) : Nil
          super(path, version)
          @found = NoOpenCall.new
        end

        def visit(node : Crystal::Call) : Bool
          @found = OpenCall.new(node, context, slot(node)) if named?(node) && open?(node)
          super
        end

        private def named?(node : Crystal::Call) : Bool
          first = node.name[0]?
          return false unless first && (first.letter? || first == '_')

          !node.name.ends_with?('=')
        end

        private def open?(node : Crystal::Call) : Bool
          start = opening(node)
          finish = node.end_location
          return false unless start && finish && @point >= start
          return false if in_block?(node, start)

          last = Document::Point.from(finish)
          @point <= (node.has_parentheses? ? last : last.advance(1))
        end

        private def opening(node : Crystal::Call) : Document::Point?
          unless node.has_parentheses?
            first = arguments(node).first?.try(&.location)
            return first ? Document::Point.from(first) : nil
          end

          name = node.name_location
          name ? Document::Point.from(name).advance(node.name_size + 1) : nil
        end

        private def in_block?(node : Crystal::Call, start : Document::Point) : Bool
          location = node.block.try(&.location)
          return false unless location

          block = Document::Point.from(location)
          block >= start && @point >= block
        end

        private def arguments(node : Crystal::Call) : Array(Crystal::ASTNode)
          given = node.args.dup
          node.named_args.try &.each { |argument| given << argument }
          given
        end

        private def slot(node : Crystal::Call) : Slot
          index = arguments(node).rindex do |argument|
            location = argument.location
            !location.nil? && @point >= Document::Point.from(location)
          end
          return PositionalSlot.new(0) unless index
          return PositionalSlot.new(index) if index < node.args.size

          named = node.named_args.try(&.[index - node.args.size]?)
          named ? NamedSlot.new(named.name) : PositionalSlot.new(index)
        end
      end
    end
  end
end
