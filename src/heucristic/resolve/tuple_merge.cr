require "./resolution"

module Heucristic
  module Resolve
    module TupleMerge
      extend self

      record Separate

      def apply(members : Array(Resolution)) : Array(Resolution)
        return members if members.count { |member| tuple?(member) } < 2

        merged = Array(Resolution).new(members.size)
        members.each { |member| add(merged, member) }
        merged
      end

      private def add(merged : Array(Resolution), member : Resolution) : Nil
        merged.each_with_index do |existing, index|
          combined = combine(existing, member)
          next if combined.is_a?(Separate)

          merged[index] = combined
          return
        end
        merged << member
      end

      private def tuple?(member : Resolution) : Bool
        member.is_a?(TypeRef) && (member.fixed_tuple? || member.labelled?) && !member.bare
      end

      private def combine(left : Resolution, right : Resolution) : TypeRef | Separate
        return Separate.new unless left.is_a?(TypeRef) && right.is_a?(TypeRef)
        return Separate.new unless tuple?(left) && tuple?(right)
        return Separate.new unless left.identity == right.identity
        return Separate.new unless left.arguments.size == right.arguments.size

        arguments = Array(Resolution).new(left.arguments.size)
        left.arguments.each_with_index do |argument, index|
          position = left.labelled? ? right.labels.index(left.labels[index]) : index
          return Separate.new unless position

          arguments << either(argument, right.arguments[position])
        end
        left.copy_with(arguments: arguments)
      end

      private def either(left : Resolution, right : Resolution) : Resolution
        return left if left.is_a?(Unknown)
        return right if right.is_a?(Unknown)

        UnionRef.join(UnionRef.members_of(left) + UnionRef.members_of(right))
      end
    end
  end
end
