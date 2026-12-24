require "compiler/crystal/syntax"
require "./context"

module Heucristic
  module Syntax
    module EnumCall
      extend self

      MACROS = {"flags", "[]"}

      def receiver_of(argument : Crystal::Path, context : Context) : Crystal::Path?
        call = context.ancestors[-2]?
        return unless call.is_a?(Crystal::Call) && MACROS.includes?(call.name)
        return unless call.args.any?(&.same?(argument))

        receiver = call.obj
        receiver if receiver.is_a?(Crystal::Path)
      end
    end
  end
end
