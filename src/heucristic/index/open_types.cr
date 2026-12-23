module Heucristic
  module Index
    class OpenTypes
      TYPES     = %w[class struct module enum lib union]
      OPENERS   = %w[def macro fun do begin case select] + TYPES
      LEADING   = %w[if unless while until]
      STATEMENT = /(?:^|[;=(\[{,]|\b(?:then|else|begin|do|return))[ \t]*\z/
      KEYWORD   = /(?<![\w@.:$])(?:#{(OPENERS + LEADING).join('|')}|end)(?![\w?!:])/
      ABSTRACT  = /\babstract[ \t]+\z/
      COMMENT   = /#(?!\{)[^\n]*/
      STRING    = /"(?:\\.|[^"\\\n])*"/

      def initialize : Nil
        @open = Array(String).new
      end

      def inside_type? : Bool
        @open.any?(&.in?(TYPES))
      end

      def read(source : String) : Nil
        text = source.gsub(STRING, "\"\"").gsub(COMMENT, "")
        text.scan(KEYWORD) do |match|
          word = match[0]
          before = match.pre_match.lines.last? || ""
          before = "" if match.pre_match.ends_with?('\n')
          if word == "end"
            @open.pop?
          elsif opens?(word, before)
            @open << word
          end
        end
      end

      private def opens?(word : String, before : String) : Bool
        return before.matches?(STATEMENT) if word.in?(LEADING)

        !(word.in?("def", "fun") && before.matches?(ABSTRACT))
      end
    end
  end
end
