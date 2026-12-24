require "compiler/crystal/syntax"
require "./synthesized"

module Heucristic
  module Index
    record RecordHead,
      name : Crystal::Path,
      type_vars : Array(String),
      superclass : Crystal::ASTNode? = nil do
      INHERITS = "<"

      def self.of(call : Crystal::Call) : RecordHead?
        return unless call.obj.nil? && Synthesized.from_name(call.name).try(&.record?)

        written = call.args[0]?
        return named(written, nil) unless written.is_a?(Crystal::Call) && written.name == INHERITS

        named(written.obj, written.args[0]?)
      end

      private def self.named(
        node : Crystal::ASTNode?,
        superclass : Crystal::ASTNode?,
      ) : RecordHead?
        case node
        in Crystal::Path then new(node, Array(String).new, superclass)
        in Crystal::Generic
          name = node.name
          return unless name.is_a?(Crystal::Path)

          type_vars = node.type_vars.compact_map { |var| variable_name(var) }
          new(name, type_vars, superclass)
        in Crystal::ASTNode, Nil then nil
        end
      end

      private def self.variable_name(node : Crystal::ASTNode) : String?
        node.names.first? if node.is_a?(Crystal::Path)
      end
    end
  end
end
