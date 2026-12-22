require "../resolve/receiver"
require "../syntax/context"
require "./gap"

module Heucristic
  module Untyped
    module Fix
      extend self

      def of(
        call : Crystal::Call,
        context : Syntax::Context,
        receiver : Resolve::Receiver,
      ) : Gap::Fixable?
        result = receiver.result_of(call, Resolve::Frame.of(context))
        return unless result.is_a?(Resolve::Unknown)

        fix = result.fix
        case fix
        in Resolve::Unknown::NoFix then nil
        in Gap::Fixable            then fix
        end
      end
    end
  end
end
