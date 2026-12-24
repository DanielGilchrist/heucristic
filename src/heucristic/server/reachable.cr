require "../index/workspace"
require "../resolve/methods"
require "../resolve/receiver"
require "../syntax/context"
require "../syntax/defined_variables"

module Heucristic
  module Server
    class Reachable
      def initialize(
        @workspace : Index::Workspace,
        @methods : Resolve::Methods,
        @receiver : Resolve::Receiver,
      ) : Nil
      end

      def on(
        receiver : Resolve::Resolved,
        call : Crystal::Call,
        context : Syntax::Context,
      ) : Array(Index::Def)
        @methods.candidates(receiver).select do |entry|
          @methods.callable_from?(entry, call, context)
        end
      end

      def at_top_level(context : Syntax::Context) : Array(Index::Def)
        @workspace.defs_of(Index::TopLevel.new).select do |entry|
          @methods.own?(entry, context.path)
        end
      end

      def variables(context : Syntax::Context) : Set(String)
        names = Set(String).new
        context.def_node.try { |definition| names.concat(Syntax::DefinedVariables.of(definition)) }
        context.blocks.each do |call|
          call.block.try &.args.each { |argument| names << argument.name }
        end
        names
      end

      def names(call : Crystal::Call, context : Syntax::Context) : Set(String)
        names = Set(String).new
        receiver = @receiver.of_call(call, context)
        if receiver.is_a?(Resolve::Resolved)
          on(receiver, call, context).each { |entry| names << entry.name }
        end
        return names if call.obj

        names.concat(variables(context))
        names.concat(at_top_level(context).map(&.name))
      end
    end
  end
end
