require "compiler/crystal/syntax"
require "../syntax/well_known"

module Heucristic
  module Resolve
    enum ClassReach
      Exact
      Subclasses

      def self.of(node : Crystal::ASTNode?) : ClassReach
        case node
        in Nil, Crystal::Path, Crystal::Generic, Crystal::TypeOf then Exact
        in Crystal::Var
          Syntax::WellKnown::SelfName.named?(node.name) ? Exact : Subclasses
        in Crystal::ASTNode then Subclasses
        end
      end
    end
  end
end
