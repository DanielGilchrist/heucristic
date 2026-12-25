require "compiler/crystal/syntax"
require "../index/accessor"

module Heucristic
  module Syntax
    class SourceParser < Crystal::Parser
      def parse_var_or_call(
        global : Bool = false,
        force_call : Bool = false,
        location : Crystal::Location = @token.location,
      ) : Crystal::ASTNode
        name = @token.value
        accessor = @def_nest == 0 && name.is_a?(String) && Index::Accessor.from_name(name)
        return super unless accessor

        with_isolated_var_scope { super }
      end
    end
  end
end
