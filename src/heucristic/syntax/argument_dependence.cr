require "./type"

module Heucristic
  module Syntax
    module ArgumentDependence
      extend self

      def within?(type : Type, free_vars : Array(String)) : Bool
        case type
        in TypeOf                        then true
        in Named                         then named?(type, free_vars)
        in SelfType, Literal, Underscore then false
        in Nilable, Splat                then within?(type.inner, free_vars)
        in Metaclass                     then within?(type.of, free_vars)
        in Union
          type.members.any? { |member| within?(member, free_vars) }
        in Generic
          named?(type.base, free_vars) ||
            type.arguments.any? { |argument| within?(argument, free_vars) } ||
            type.named_arguments.any? { |argument| within?(argument.type, free_vars) }
        in Proc
          output = type.output
          type.inputs.any? { |input| within?(input, free_vars) } ||
            (!output.nil? && within?(output, free_vars))
        end
      end

      private def named?(type : Named, free_vars : Array(String)) : Bool
        type.names.size == 1 && !type.global? && free_vars.includes?(type.names[0])
      end
    end
  end
end
