require "compiler/crystal/syntax"
require "../syntax"
require "../syntax/broken"

module Heucristic
  module Index
    module MacroTail
      extend self

      record Leaves
      record Calls, name : String
      record Open

      alias Tail = Leaves | Calls | Open

      PLACEHOLDER = "z"

      def of(node : Crystal::Macro) : Array(Tail)
        tails = Array(Tail).new
        endings(node.body, tails)
        tails
      end

      def of_tree(tree : Crystal::ASTNode) : Tail
        last = tree.is_a?(Crystal::Expressions) ? tree.expressions.last? : tree
        case last
        in Crystal::Return, Crystal::Next, Crystal::Break then Leaves.new
        in Crystal::Call
          last.obj.nil? && last.block.nil? ? Calls.new(last.name) : Open.new
        in Crystal::ASTNode, Nil then Open.new
        end
      end

      private def endings(body : Crystal::ASTNode, tails : Array(Tail)) : Nil
        pieces = body.is_a?(Crystal::Expressions) ? body.expressions : [body]
        last = pieces.reverse_each.find { |piece| !blank?(piece) }
        if last.is_a?(Crystal::MacroIf)
          endings(last.then, tails)
          endings(last.else, tails)
        else
          tails << written(pieces)
        end
      end

      private def written(pieces : Array(Crystal::ASTNode)) : Tail
        source = String.build { |io| pieces.each { |piece| write(piece, io) } }
        tree = Syntax.parse(source, "")
        tree.is_a?(Syntax::Broken) ? Open.new : of_tree(tree)
      end

      private def write(piece : Crystal::ASTNode, io : IO) : Nil
        case piece
        in Crystal::MacroLiteral then io << piece.value
        in Crystal::MacroExpression
          io << PLACEHOLDER if piece.output?
        in Crystal::MacroVar then io << PLACEHOLDER
        in Crystal::ASTNode  then io << '\n'
        end
      end

      private def blank?(piece : Crystal::ASTNode) : Bool
        case piece
        in Crystal::MacroLiteral    then piece.value.blank?
        in Crystal::MacroExpression then !piece.output?
        in Crystal::ASTNode         then false
        end
      end
    end
  end
end
