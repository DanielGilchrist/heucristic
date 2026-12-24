require "compiler/crystal/syntax"
require "../document/region"
require "../document/text"
require "./macro_pieces"

module Heucristic
  module Syntax
    module MacroWords
      extend self

      COMMENT = /(?:\A|\s)#(?!\{)/

      def of(
        node : Crystal::ASTNode,
        text : Document::Text,
        pattern : Regex,
      ) : Array(Document::Point)
        found = Array(Document::Point).new
        MacroPieces.of(node).literals.each do |literal|
          (literal.first.line..literal.last.line).each do |number|
            line = text.line?(number - 1)
            next unless line

            line.scan(pattern) do |match|
              point = Document::Point.new(number, match.begin + 1)
              found << point if literal.includes?(point) && !COMMENT.matches?(match.pre_match)
            end
          end
        end
        found
      end

      def called(name : String) : Regex
        bare = name.rchop('=')
        finish = bare.ends_with?('?') || bare.ends_with?('!') ? "(?!\\w)" : "(?![\\w?!])"
        /(?<![\w@:"])#{Regex.escape(bare)}#{Regex.new(finish)}(?!:(?!:))/
      end

      def local(name : String) : Regex
        /(?<![\w@:".])#{Regex.escape(name)}(?![\w?!(])(?!:(?!:))/
      end

      def constant(name : String) : Regex
        /(?<![\w@"])(?<!(?<!:):)#{Regex.escape(name)}(?!\w)/
      end

      def variable(name : String) : Regex
        /(?<![\w@])#{Regex.escape(name)}(?!\w)/
      end
    end
  end
end
