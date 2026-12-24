require "../resolve/methods"
require "../resolve/resolution"
require "../core_type"
require "../resolve/precision"

module Heucristic
  module Check
    struct Fit
      VOID = Index::Public.new("Void")

      def initialize(@methods : Resolve::Methods) : Nil
      end

      def checkable?(expected : Resolve::Resolution) : Bool
        case expected
        in Resolve::TypeRef
          !expected.is?(:nil) && !expected.is?(:no_return) && expected.identity != VOID
        in Resolve::UnionRef
          expected.members.all?(Resolve::TypeRef)
        in Resolve::MetaRef, Resolve::TypeVar, Resolve::Unknown, Resolve::ProgramRef
          false
        end
      end

      def fits?(
        expected : Resolve::Resolution,
        actual : Resolve::Resolved,
        precision : Resolve::Precision,
      ) : Bool
        return true if actual.is_a?(Resolve::TypeVar) || actual.is_a?(Resolve::MetaRef)
        if actual.is_a?(Resolve::UnionRef)
          members = actual.members
          return members.all? { |member| member_fits?(expected, member) } if precision.exact?

          return members.any? { |member| member_fits?(expected, member) }
        end

        @methods.admits?(expected, actual, :assignment) ||
          (!precision.exact? && @methods.admits?(expected, actual, :subtype))
      end

      def member_fits?(expected : Resolve::Resolution, member : Resolve::Resolution) : Bool
        member.is_a?(Resolve::Unknown) || fits?(expected, member, :exact)
      end

      def numeric?(expected : Resolve::Resolution) : Bool
        case expected
        in Resolve::TypeRef
          expected.core.try(&.numeric?) || false
        in Resolve::UnionRef
          expected.members.any? { |member| numeric?(member) }
        in Resolve::MetaRef, Resolve::TypeVar, Resolve::Unknown, Resolve::ProgramRef then true
        end
      end

      def nilable?(expected : Resolve::Resolution) : Bool
        case expected
        in Resolve::TypeRef then expected.is?(:nil)
        in Resolve::UnionRef
          expected.members.any? do |member|
            member.is_a?(Resolve::Unknown) || (member.is_a?(Resolve::TypeRef) && member.is?(:nil))
          end
        in Resolve::MetaRef, Resolve::TypeVar, Resolve::Unknown, Resolve::ProgramRef then true
        end
      end
    end
  end
end
