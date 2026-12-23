module Heucristic
  module Index
    class Nesting
      record Opener, keyword : String, caller : String?

      BRACE     = "{"
      TYPES     = %w[class struct module enum lib union]
      OPENERS   = %w[def macro fun do begin case select] + TYPES
      LEADING   = %w[if unless while until]
      STATEMENT = /(?:^|[;=(\[{,]|\b(?:then|else|begin|do|return))[ \t]*\z/
      KEYWORD   = /[{}]|(?<![\w@.:$])(?:#{(OPENERS + LEADING).join('|')}|end)(?![\w?!:])/
      ABSTRACT  = /\babstract[ \t]+\z/
      COMMENT   = /#(?!\{)[^\n]*/
      STRING    = /"(?:\\.|[^"\\\n])*"/
      CALLER    = /\A\s*(?:[A-Z][\w:]*\.)?([a-z_]\w*[?!]?)(?=[\s(])/

      def initialize : Nil
        @open = Array(Opener).new
        @line = ""
      end

      def inside_type? : Bool
        @open.any?(&.keyword.in?(TYPES))
      end

      def callers : Array(String)
        @open.compact_map(&.caller)
      end

      def called_on_line : String?
        CALLER.match(@line).try(&.[1])
      end

      def expression : Nil
        @line += "expression"
      end

      def read(source : String) : Nil
        text = source.gsub(STRING, "\"\"").gsub(COMMENT, "")
        position = 0
        text.scan(KEYWORD) do |match|
          advance(text[position...match.begin])
          position = match.begin
          nest(match[0])
        end
        advance(text[position..])
      end

      private def advance(text : String) : Nil
        _, newline, rest = text.rpartition('\n')
        @line = newline.empty? ? @line + rest : rest
      end

      private def nest(word : String) : Nil
        case word
        when "end"
          while @open.last?.try(&.keyword) == BRACE
            @open.pop?
          end
          @open.pop?
        when "}"
          @open.pop? if @open.last?.try(&.keyword) == BRACE
        else
          @open << Opener.new(word, caller_of(word)) if opens?(word)
        end
      end

      private def caller_of(word : String) : String?
        called_on_line if word.in?("do", BRACE)
      end

      private def opens?(word : String) : Bool
        return @line.matches?(STATEMENT) if word.in?(LEADING)

        !(word.in?("def", "fun") && @line.matches?(ABSTRACT))
      end
    end
  end
end
