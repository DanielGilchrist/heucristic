require "./resolution"

module Heucristic
  module Resolve
    module TypeVars
      def self.any?(resolution : Resolution) : Bool
        case resolution
        in TypeVar             then true
        in TypeRef             then resolution.arguments.any? { |argument| any?(argument) }
        in UnionRef            then resolution.members.any? { |member| any?(member) }
        in MetaRef             then any?(resolution.of)
        in Unknown, ProgramRef then false
        end
      end

      def self.in(resolution : Resolution) : Array(String)
        case resolution
        in TypeVar             then [resolution.name]
        in TypeRef             then resolution.arguments.flat_map { |argument| self.in(argument) }
        in UnionRef            then resolution.members.flat_map { |member| self.in(member) }
        in MetaRef             then self.in(resolution.of)
        in Unknown, ProgramRef then Array(String).new
        end
      end
    end
  end
end
