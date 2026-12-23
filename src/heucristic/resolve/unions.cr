require "./containment"
require "./resolution"
require "./scope"
require "./types"

module Heucristic
  module Resolve
    class Unions
      def initialize(@types : Types) : Nil
      end

      def union(resolutions : Array(Resolution)) : Resolution
        members = Array(Resolution).new
        resolutions.each do |resolution|
          return resolution if resolution.is_a?(Unknown)
          next if resolution.is_a?(TypeRef) && resolution.is?(:no_return)
          UnionRef.members_of(resolution).each do |inner|
            members << inner unless members.includes?(inner)
          end
        end
        return TypeRef.of(:no_return) if members.empty?

        UnionRef.join(absorb(members))
      end

      def covers?(ancestor : TypeRef, descendant : TypeRef) : Bool
        return true if ancestor.identity == descendant.identity

        chain = @types.ancestors(descendant.identity)
        !chain.is_a?(Unknown) && chain.includes?(ancestor.identity)
      end

      def containment(outer : TypeRef, inner : TypeRef) : Containment
        return Containment::Outside unless covers?(outer, inner)
        return Containment::Inside if outer.arguments.empty? || outer == inner
        return tuple_containment(outer, inner) if outer.is?(:tuple) || outer.is?(:named_tuple)

        arguments = arguments_as(outer.identity, inner)
        return Containment::Unclear if arguments.size != outer.arguments.size

        found = Containment::Inside
        arguments.each_with_index do |argument, index|
          case same(outer.arguments[index], argument)
          in .outside? then return Containment::Outside
          in .unclear? then found = Containment::Unclear
          in .inside?  then nil
          end
        end
        found
      end

      def metaclass_of(resolved : Resolution) : Resolution
        case resolved
        in TypeRef, TypeVar then MetaRef.new(resolved)
        in UnionRef
          members = Array(Resolution).new(resolved.members.size)
          resolved.members.each { |member| members << metaclass_of(member) }
          UnionRef.new(members)
        in MetaRef, Unknown then resolved
        in ProgramRef
          Unknown.new(:unsupported, "the metaclass of the top-level program")
        end
      end

      def rebind(resolution : Resolution, scope : Scope) : Resolution
        case resolution
        in TypeVar then scope.bound(resolution.name) || resolution
        in TypeRef
          TypeRef.new(
            resolution.identity,
            resolution.arguments.map { |arg| rebind(arg, scope) },
            bare: resolution.bare,
            variadic: resolution.variadic,
          )
        in UnionRef then union(resolution.members.map { |member| rebind(member, scope) })
        in MetaRef
          inner = rebind(resolution.of, scope)
          inner.is_a?(TypeRef) || inner.is_a?(TypeVar) ? MetaRef.new(inner) : resolution
        in Unknown, ProgramRef then resolution
        end
      end

      private def tuple_containment(outer : TypeRef, inner : TypeRef) : Containment
        return Containment::Unclear if outer.variadic || inner.variadic || inner.bare
        return Containment::Outside if outer.arguments.size != inner.arguments.size
        return Containment::Outside if outer.labels.sort != inner.labels.sort

        Containment::Unclear
      end

      private def arguments_as(owner : Index::Identity, type : TypeRef) : Array(Resolution)
        return type.arguments if type.identity == owner
        return Array(Resolution).new if @types.splat_index_of(owner)

        bindings = @types.bindings(type, owner)
        return Array(Resolution).new if bindings.is_a?(Unknown)

        @types.type_vars_of(owner).compact_map do |name|
          bindings.find(&.name.==(name)).try(&.value)
        end
      end

      private def same(left : Resolution, right : Resolution) : Containment
        return Containment::Unclear unless settled?(left) && settled?(right)

        alike?(left, right) ? Containment::Inside : Containment::Outside
      end

      private def alike?(left : Resolution, right : Resolution) : Bool
        if left.is_a?(TypeRef) && right.is_a?(TypeRef)
          return false if left.identity != right.identity || left.labels != right.labels

          return all_alike?(left.arguments, right.arguments)
        end
        return alike?(left.of, right.of) if left.is_a?(MetaRef) && right.is_a?(MetaRef)
        return left == right unless left.is_a?(UnionRef) && right.is_a?(UnionRef)

        left.members.size == right.members.size && left.members.all? do |member|
          right.members.any? { |other| alike?(member, other) }
        end
      end

      private def all_alike?(lefts : Array(Resolution), rights : Array(Resolution)) : Bool
        return false if lefts.size != rights.size

        lefts.each_with_index.all? { |left, index| alike?(left, rights[index]) }
      end

      private def settled?(type : Resolution) : Bool
        case type
        in TypeRef
          !@types.unapplied_generic?(type) && type.arguments.all? { |part| settled?(part) }
        in UnionRef                     then type.members.all? { |part| settled?(part) }
        in MetaRef                      then settled?(type.of)
        in TypeVar, Unknown, ProgramRef then false
        end
      end

      private def absorb(members : Array(Resolution)) : Array(Resolution)
        return members if members.size < 2

        members.reject do |member|
          next false unless member.is_a?(TypeRef)

          members.any? do |other|
            other.is_a?(TypeRef) && other.identity != member.identity &&
              other.arguments.empty? && covers?(other, member)
          end
        end
      end
    end
  end
end
