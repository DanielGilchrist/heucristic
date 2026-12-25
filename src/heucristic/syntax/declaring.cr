require "compiler/crystal/syntax"
require "../index/accessor"

module Heucristic
  module Syntax
    module Declaring
      def self.accessor?(node : Crystal::ASTNode?) : Bool
        node.is_a?(Crystal::Call) && node.obj.nil? && !Index::Accessor.from_name(node.name).nil?
      end

      def self.each_evaluated(call : Crystal::Call, & : Crystal::ASTNode -> Nil) : Nil
        return if accessor?(call)

        call.obj.try { |obj| yield obj }
        call.args.each { |argument| yield argument unless argument.is_a?(Crystal::TypeDeclaration) }
        call.named_args.try &.each { |argument| yield argument }
        call.block_arg.try { |argument| yield argument }
        call.block.try { |block| yield block }
      end

      def self.each_apart(call : Crystal::Call, & : Crystal::ASTNode -> Nil) : Nil
        accessor = accessor?(call)
        call.args.each do |argument|
          case argument
          when Crystal::TypeDeclaration
            argument.value.try { |value| yield value }
          when Crystal::Assign
            yield argument.value if accessor
          end
        end
        call.block.try { |block| yield block } if accessor
      end
    end
  end
end
