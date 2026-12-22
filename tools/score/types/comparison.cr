require "../../../src/heucristic/resolve/types"

module Score
  module Types
    class Comparison
      enum Verdict
        Same
        Wider
        Merged
        Wrong
      end

      VOID = Heucristic::Index::Public.new("Void")

      alias Resolution = Heucristic::Resolve::Resolution
      alias TypeRef = Heucristic::Resolve::TypeRef
      alias UnionRef = Heucristic::Resolve::UnionRef
      alias MetaRef = Heucristic::Resolve::MetaRef
      alias TypeVar = Heucristic::Resolve::TypeVar

      def initialize(@types : Heucristic::Resolve::Types) : Nil
      end

      def verdict(ours : Resolution, theirs : Resolution) : Verdict
        return Verdict::Same if covers?(ours, theirs) && covers?(theirs, ours)
        return Verdict::Wider if covers?(ours, theirs)

        merged?(ours, theirs) ? Verdict::Merged : Verdict::Wrong
      end

      def complete?(type : Resolution) : Bool
        case type
        in Heucristic::Resolve::Unknown             then false
        in TypeRef                                  then all_complete?(type.arguments)
        in UnionRef                                 then all_complete?(type.members)
        in MetaRef                                  then complete?(type.of)
        in TypeVar, Heucristic::Resolve::ProgramRef then true
        end
      end

      private def all_complete?(types : Array(Resolution)) : Bool
        types.all? { |type| complete?(type) }
      end

      private def covers?(ours : Resolution, theirs : Resolution) : Bool
        return true if ours == theirs

        candidates = UnionRef.members_of(unaliased(ours))
        UnionRef.members_of(unaliased(theirs)).all? do |member|
          candidates.any? { |candidate| accepts?(candidate, member) }
        end
      end

      private def unaliased(type : Resolution) : Resolution
        return type unless type.is_a?(TypeRef) && type.arguments.empty?
        identity = type.identity
        return type unless identity.is_a?(Heucristic::Index::Public)

        named = Heucristic::Syntax::Named.new(identity.name.split("::"), true)
        scope = Heucristic::Resolve::Scope.new(
          Heucristic::Index::TopLevel.new, Array(String).new
        )
        resolved = @types.resolve(named, scope)
        resolved.is_a?(UnionRef) ? resolved : type
      end

      private def merged?(ours : Resolution, theirs : Resolution) : Bool
        UnionRef.members_of(theirs).all? do |member|
          UnionRef.members_of(ours).any? do |candidate|
            accepts?(candidate, member) || accepts?(member, candidate)
          end
        end
      end

      private def accepts?(wanted : Resolution, given : Resolution) : Bool
        return true if wanted.to_s == given.to_s || wanted.is_a?(TypeVar)
        return true if empty?(wanted) && empty?(given)
        return true if given.is_a?(TypeRef) && given.is?(:no_return)
        if wanted.is_a?(MetaRef) && given.is_a?(MetaRef)
          return accepts?(wanted.of, given.of)
        end
        return false unless wanted.is_a?(TypeRef) && given.is_a?(TypeRef)
        return arguments_accept?(wanted, given) if wanted.identity == given.identity

        chain = @types.ancestors(given.identity)
        chain.is_a?(Array(Heucristic::Index::Identity)) && chain.includes?(wanted.identity)
      end

      private def empty?(type : Resolution) : Bool
        type.is_a?(TypeRef) && (type.is?(:nil) || type.identity == VOID)
      end

      private def arguments_accept?(wanted : TypeRef, given : TypeRef) : Bool
        return true if wanted.arguments.empty? || given.arguments.empty? || wanted.variadic
        return false unless wanted.arguments.size == given.arguments.size
        return false unless wanted.labels == given.labels

        wanted.arguments.each_with_index.all? do |argument, index|
          covers?(argument, given.arguments[index])
        end
      end
    end
  end
end
