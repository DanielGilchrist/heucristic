require "compiler/crystal/syntax"
require "../index/workspace"
require "../index/synthesized"
require "../index/macro_call"
require "../resolve/scope"
require "../resolve/types"
require "./environment"

module Heucristic
  module Check
    module MacroArguments
      extend self

      def within?(
        ancestors : Array(Crystal::ASTNode),
        context : Syntax::Context,
        environment : Environment,
      ) : Bool
        workspace = environment.workspace
        ancestors.each_with_index do |node, index|
          return true if node.is_a?(Crystal::Annotation)
          next unless node.is_a?(Crystal::Call)
          next unless Index::MacroCall.like?(node, workspace) ||
                      inherited?(node, context, environment)

          block = node.block
          return true if block.nil? || !ancestors[index + 1]?.try(&.same?(block))
          next if Index::MacroCall.splices_block?(node, workspace)

          return true unless Index::Synthesized.from_name(node.name).try(&.record?)
        end
        false
      end

      private def inherited?(
        call : Crystal::Call,
        context : Syntax::Context,
        environment : Environment,
      ) : Bool
        path = call.obj
        return false unless path.is_a?(Crystal::Path)

        macros = Index::MacroCall.fitting(call, environment.workspace)
        return false if macros.empty?

        named = Syntax::Named.new(path.names, path.global?)
        type = environment.types.locate(named, Resolve::Scope.of(context))
        return false if type.is_a?(Resolve::Unknown)

        levels = environment.methods.levels(type)
        macros.any? { |entry| levels.any? { |level| level == entry.owner } }
      end
    end
  end
end
