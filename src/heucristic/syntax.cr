require "compiler/crystal/syntax"
require "./syntax/broken"
require "./syntax/fragment_parser"
require "./syntax/recovered"
require "./syntax/recovery"
require "./syntax/source_parser"
require "./syntax/variable_restorer"

module Heucristic
  module Syntax
    extend self

    def parse_fragment(
      source : String,
      path : String,
      at : Crystal::Location,
      place : FragmentPlace,
      variables : Set(String) = Set(String).new,
    ) : Crystal::ASTNode | Broken
      parser = FragmentParser.new(source, variables, place)
      parser.filename = path
      parser.wants_doc = true
      parser.line_number = at.line_number
      parser.column_number = at.column_number
      parsed = parser.parse
      variables.empty? ? parsed : parsed.transform(VariableRestorer.new(variables))
    rescue error : Crystal::SyntaxException
      Broken.new(
        error.message || "syntax error",
        Document::Point.new(error.line_number, error.column_number),
        error.size,
      )
    end

    def recover(source : String, path : String) : Crystal::ASTNode | Recovered | Broken
      Recovery.recover(source, path)
    end

    def parse(source : String, path : String) : Crystal::ASTNode | Broken
      parser = SourceParser.new(source)
      parser.filename = path
      parser.wants_doc = true
      parser.parse
    rescue error : Crystal::SyntaxException
      Broken.new(
        error.message || "syntax error",
        Document::Point.new(error.line_number, error.column_number),
        error.size,
      )
    end
  end
end
