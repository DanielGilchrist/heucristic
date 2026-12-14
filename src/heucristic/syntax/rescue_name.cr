require "compiler/crystal/syntax"
require "../document/text"

module Heucristic
  module Syntax
    module RescueName
      KEYWORD = /\Arescue\s+/

      def self.location(clause : Crystal::Rescue, text : Document::Text) : Crystal::Location?
        start = clause.location
        return unless start && clause.name

        tail = text.line?(start.line_number - 1).try(&.[(start.column_number - 1)..]?)
        keyword = tail.try(&.match(KEYWORD))
        return unless keyword

        column = start.column_number + keyword[0].size
        Crystal::Location.new(start.filename, start.line_number, column)
      end
    end
  end
end
