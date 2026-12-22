require "../../../src/heucristic/resolve/types"
require "../../../src/heucristic/syntax"
require "../../../src/heucristic/syntax/type_reader"

module Score
  module Types
    record Unreadable, text : String

    class CompiledType
      def initialize(@types : Heucristic::Resolve::Types) : Nil
      end

      def read(
        text : String,
        type_vars : Array(String),
      ) : Heucristic::Resolve::Resolved | Unreadable
        tree = Heucristic::Syntax.parse("compiled : #{text.delete('+')}", "compiled.cr")
        return Unreadable.new(text) unless tree.is_a?(Crystal::TypeDeclaration)

        type = Heucristic::Syntax::TypeReader.read(tree.declared_type)
        scope = Heucristic::Resolve::Scope.new(Heucristic::Index::TopLevel.new, type_vars)
        resolved = @types.resolve(type, scope)
        resolved.is_a?(Heucristic::Resolve::Unknown) ? Unreadable.new(text) : resolved
      end
    end
  end
end
