require "compiler/crystal/syntax"

module Heucristic
  module Syntax
    module AssignTargets
      extend self

      def each(node : Crystal::MultiAssign, & : Crystal::ASTNode ->) : Nil
        node.targets.each { |target| yield target.is_a?(Crystal::Splat) ? target.exp : target }
      end

      def each_single(
        node : Crystal::MultiAssign,
        & : Crystal::ASTNode, Crystal::ASTNode? ->
      ) : Nil
        splat = node.targets.index(&.is_a?(Crystal::Splat))
        node.targets.each_with_index do |target, index|
          next if index == splat

          position = splat && index > splat ? index - node.targets.size : index
          yield target, listed?(node) ? node.values[position]? : nil
        end
      end

      def value_of(node : Crystal::MultiAssign, name : String) : Crystal::ASTNode?
        index = index_of(node, name)
        return unless index

        splat = node.targets.index(&.is_a?(Crystal::Splat))
        return element(node, index, index) if splat.nil? || index < splat
        return element(node, index, index - node.targets.size) if index > splat

        collected(node, index, index - node.targets.size)
      end

      private def index_of(node : Crystal::MultiAssign, name : String) : Int32?
        index = 0
        each(node) do |target|
          return index if target.is_a?(Crystal::Var) && target.name == name

          index += 1
        end
        nil
      end

      private def element(
        node : Crystal::MultiAssign,
        index : Int32,
        position : Int32,
      ) : Crystal::ASTNode?
        return node.values[position]? if listed?(node)

        read(node.values[0], Crystal::NumberLiteral.new(position))
      end

      private def collected(
        node : Crystal::MultiAssign,
        first : Int32,
        last : Int32,
      ) : Crystal::ASTNode
        source = listed?(node) ? Crystal::TupleLiteral.new(node.values) : node.values[0]
        range = Crystal::RangeLiteral.new(
          Crystal::NumberLiteral.new(first), Crystal::NumberLiteral.new(last), false
        )
        read(source, range)
      end

      private def listed?(node : Crystal::MultiAssign) : Bool
        node.values.size > 1
      end

      private def read(source : Crystal::ASTNode, at : Crystal::ASTNode) : Crystal::Call
        Crystal::Call.new(source, "[]", [at] of Crystal::ASTNode)
      end
    end
  end
end
