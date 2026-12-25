require "../core_type"
require "../index/def"
require "../index/identity"
require "../index/instance_var"

module Heucristic
  module Resolve
    record TypeRef,
      identity : Index::Identity,
      arguments : Array(Resolution),
      labels : Array(String) = Array(String).new,
      bare : Bool = false,
      variadic : Bool = false do
      def self.unsized_tuple(element : Resolution) : TypeRef
        new(CoreType::Tuple.identity, [element] of Resolution, variadic: true)
      end

      def self.of(core : CoreType) : TypeRef
        new(Index::Public.new(core.type_name), Array(Resolution).new)
      end

      def self.of(core : CoreType, arguments : Array(Resolution)) : TypeRef
        new(Index::Public.new(core.type_name), arguments)
      end

      def core : CoreType?
        current = identity
        current.is_a?(Index::Public) ? CoreType.from_name(current.name) : nil
      end

      def is?(core : CoreType) : Bool
        current = identity
        current.is_a?(Index::Public) && current.name == core.type_name
      end

      def fixed_tuple? : Bool
        is?(:tuple) && !variadic && !bare
      end

      def labelled? : Bool
        !labels.empty?
      end

      def to_s(io : IO) : Nil
        io << identity
        if variadic
          io << "(*" << arguments[0] << ')'
          return
        end
        if arguments.empty?
          io << "()" if is?(:tuple) && !bare
          return
        end

        io << '('
        if labelled?
          labels.each_with_index do |label, index|
            io << ", " if index > 0
            io << label << ": " << arguments[index]
          end
        else
          arguments.join(io, ", ")
        end
        io << ')'
      end
    end

    record UnionRef, members : Array(Resolution) do
      def self.members_of(resolution : Resolution) : Array(Resolution)
        resolution.is_a?(UnionRef) ? resolution.members : [resolution] of Resolution
      end

      def self.join(members : Array(Resolution)) : Resolution
        return TypeRef.of(:no_return) if members.empty?

        merged = TupleMerge.apply(members.uniq!)
        merged.size == 1 ? merged[0] : new(merged)
      end

      def to_s(io : IO) : Nil
        members.join(io, " | ")
      end
    end

    record TypeVar, name : String do
      def to_s(io : IO) : Nil
        io << name
      end
    end

    record MetaRef, of : TypeRef | UnionRef | TypeVar do
      def owner : Index::Identity?
        type = of
        case type
        in TypeRef  then type.identity
        in UnionRef then CoreType::Union.identity
        in TypeVar  then nil
        end
      end

      def to_s(io : IO) : Nil
        of.is_a?(UnionRef) ? io << '(' << of << ')' : io << of
        io << ".class"
      end
    end

    record ProgramRef do
      IDENTITY = Index::Public.new("top-level")

      def identity : Index::Identity
        IDENTITY
      end

      def to_s(io : IO) : Nil
        io << IDENTITY
      end
    end

    alias Resolved = TypeRef | UnionRef | MetaRef | TypeVar | ProgramRef

    record Unknown, reason : Reason, detail : String, fix : Fix = NoFix.new do
      record MissingReturn, definition : Index::Def
      record UndeclaredInstanceVar, variable : Index::InstanceVar
      record NoFix

      alias Fix = MissingReturn | UndeclaredInstanceVar | NoFix

      enum Reason
        NoAnnotation
        UnresolvedName
        FreeVariable
        NonTypeArgument
        Unsupported
        Cycle
        InferenceNeeded
        Ambiguous
        TooDeep
        Macro
        Splatted
      end

      def_equals_and_hash reason, detail

      def to_s(io : IO) : Nil
        io << "unknown (" << reason.to_s.underscore.gsub('_', ' ') << ": " << detail << ')'
      end
    end

    alias Resolution = Resolved | Unknown
  end
end

require "./tuple_merge"
