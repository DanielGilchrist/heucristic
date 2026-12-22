require "compiler/crystal/syntax"

module Heucristic
  module Index
    class AssignableParameters
      def initialize(@definition : Crystal::Def) : Nil
        @reassigned = Set(String).new
      end

      def reassign(target : Crystal::ASTNode) : Nil
        @reassigned << target.name if target.is_a?(Crystal::Var)
      end

      def name : String
        @definition.name
      end

      def signature : Crystal::Def
        kept = @definition.args.reject { |argument| @reassigned.includes?(argument.name) }
        splat = @definition.splat_index.try { |index| @definition.args[index]? }
        Crystal::Def.new(
          @definition.name,
          kept,
          receiver: @definition.receiver,
          block_arg: kept_parameter(@definition.block_arg),
          return_type: @definition.return_type,
          splat_index: splat ? kept.index(&.same?(splat)) : nil,
          double_splat: kept_parameter(@definition.double_splat),
          free_vars: @definition.free_vars,
        ).at(@definition)
      end

      private def kept_parameter(argument : Crystal::Arg?) : Crystal::Arg?
        argument unless argument.nil? || @reassigned.includes?(argument.name)
      end
    end
  end
end
