require "compiler/crystal/syntax"
require "./defined_variables"

module Heucristic
  module Syntax
    class FragmentVariables < Crystal::Visitor
      ASSIGNED = /(?<![\w@.:])([a-z_]\w*) *(?:[-+*\/%&|]{0,2}=)(?![=~>])/

      def self.before(
        place : Crystal::Location?,
        definition : Crystal::Def?,
        root : Crystal::ASTNode?,
      ) : Set(String)
        body = definition ? definition.body : root
        names = if definition
                  DefinedVariables.of(definition)
                elsif root
                  DefinedVariables.at_top_level(root)
                else
                  Set(String).new
                end
        body.accept(new(names, place)) if body && place
        names
      end

      def initialize(@names : Set(String), @place : Crystal::Location) : Nil
      end

      def visit(node : Crystal::MacroLiteral) : Bool
        location = node.location
        return false unless location && before?(location)

        node.value.scan(ASSIGNED) { |match| @names << match[1] }
        false
      end

      def visit(
        node : Crystal::Def | Crystal::Macro | Crystal::ClassDef | Crystal::ModuleDef |
               Crystal::LibDef | Crystal::EnumDef,
      ) : Bool
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end

      private def before?(location : Crystal::Location) : Bool
        {location.line_number, location.column_number} < {@place.line_number, @place.column_number}
      end
    end
  end
end
