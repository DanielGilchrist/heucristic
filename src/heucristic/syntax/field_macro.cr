require "compiler/crystal/syntax"
require "./context"
require "./name_start"

module Heucristic
  module Syntax
    module FieldMacro
      extend self

      NAMES = {"def_equals", "def_hash", "def_equals_and_hash"}

      def field?(node : Crystal::Call, context : Context) : Bool
        call = context.ancestors[-2]?
        return false unless call.is_a?(Crystal::Call) && node.obj.nil?

        call.obj.nil? && NAMES.includes?(call.name) && call.args.any?(&.same?(node))
      end

      def fields(call : Crystal::Call, name : String) : Array(Document::Point)
        return Array(Document::Point).new unless call.obj.nil?

        call.args.compact_map do |argument|
          written = name_in(argument)
          NameStart.of(argument) if written == name
        end
      end

      private def name_in(argument : Crystal::ASTNode) : String?
        case argument
        in Crystal::Call                                  then bare(argument)
        in Crystal::Var                                   then argument.name
        in Crystal::SymbolLiteral, Crystal::StringLiteral then argument.value
        in Crystal::ASTNode                               then nil
        end
      end

      private def bare(call : Crystal::Call) : String?
        call.name if call.obj.nil?
      end
    end
  end
end
