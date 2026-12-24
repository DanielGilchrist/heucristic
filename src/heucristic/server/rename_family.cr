require "../index/entry"
require "../index/workspace"
require "../resolve/methods"
require "../resolve/types"
require "./references"
require "./rename_spot"

module Heucristic
  module Server
    class RenameFamily
      record Variable, name : String, owner : Index::Identity

      getter defs : Array(Index::Def)
      getter variables : Array(Variable)
      getter types : Array(Index::Namespace | Index::Alias | Index::Constant)

      def initialize(
        @workspace : Index::Workspace,
        @types_index : Resolve::Types,
        @methods : Resolve::Methods,
        @references : References,
      ) : Nil
        @defs = Array(Index::Def).new
        @variables = Array(Variable).new
        @shared = Set(Variable).new
        @types = Array(Index::Namespace | Index::Alias | Index::Constant).new
      end

      def add(entry : Index::Entry) : Nil
        case entry
        in Index::Def                     then add_def(entry)
        in Index::InstanceVar             then add_variable(entry.name, entry.owner)
        in Index::Constant                then add_constant(entry)
        in Index::Namespace, Index::Alias then @types << entry
        end
      end

      def add_variable(name : String, owner : Index::Identity) : Nil
        return if @shared.includes?(Variable.new(name, owner))

        receiver = name.starts_with?("@@") ? Index::Receiver::Metaclass : Index::Receiver::Instance
        @variables << Variable.new(name, owner)
        owners = @references.owners_sharing(name, owner)
        owners.each { |sharing| @shared << Variable.new(name, sharing) }
        owners.each do |sharing|
          spellings(name.lstrip('@')) do |spelling|
            @workspace.each_named(spelling, sharing) do |entry|
              add_def(entry) if entry.origin.property? && entry.receiver == receiver
            end
          end
        end
      end

      def form_of(entry : Index::Def) : RenameSpot::Form
        return RenameSpot::Form::Predicate if entry.origin.enum_predicate?
        return RenameSpot::Form::Bare if entry.name.ends_with?('=')
        return RenameSpot::Form::Plain unless paired?

        entry.name.ends_with?('?') ? RenameSpot::Form::Query : RenameSpot::Form::Bare
      end

      def type_form : RenameSpot::Form
        enum_member = @defs.any?(&.origin.enum_predicate?)
        enum_member ? RenameSpot::Form::Member : RenameSpot::Form::Constant
      end

      def alike(entry : Index::Def, name : String) : Array(Index::Def)
        found = Array(Index::Def).new
        each_related_owner(entry.owner) do |owner|
          @workspace.each_named(name, owner) do |other|
            found << other if other.receiver == entry.receiver && overlap?(entry, other)
          end
        end
        found
      end

      private def paired? : Bool
        @defs.any? { |entry| entry.origin.property? || entry.name.ends_with?('=') }
      end

      private def spellings(base : String, & : String ->) : Nil
        yield base
        yield "#{base}?"
        yield "#{base}="
      end

      private def add_def(entry : Index::Def) : Nil
        return if @defs.includes?(entry)

        @defs << entry
        case entry.origin
        in .written? then nil
        in .accessor?, .field?
          owner = entry.owner
          if owner.is_a?(Index::Identity)
            sign = entry.receiver.metaclass? ? "@@" : "@"
            add_variable("#{sign}#{entry.name.rchop('=').rchop('?')}", owner)
          end
        in .enum_predicate?
          members(entry.path).each do |member|
            add_constant(member) if member.name_span == entry.name_span
          end
        in .forwarded?, .derived?, .external? then return
        end
        partner(entry)
        alike(entry, entry.name).each { |other| add_def(other) }
      end

      private def members(path : String) : Array(Index::Constant)
        @workspace.file(path).try(&.constants) || Array(Index::Constant).new
      end

      private def add_constant(entry : Index::Constant) : Nil
        return if @types.includes?(entry)

        @types << entry
        @workspace.file(entry.path).try &.defs.each do |predicate|
          next unless predicate.origin.enum_predicate? && predicate.name_span == entry.name_span

          add_def(predicate)
        end
      end

      private def partner(entry : Index::Def) : Nil
        return if entry.name.ends_with?('?') || entry.name.ends_with?('!')

        setter = entry.name.ends_with?('=')
        name = setter ? entry.name.rchop('=') : "#{entry.name}="
        @workspace.each_named(name, entry.owner) do |other|
          next unless other.receiver == entry.receiver
          next unless (setter ? other : entry).arity.accepts?(0)

          add_def(other)
        end
      end

      private def overlap?(entry : Index::Def, other : Index::Def) : Bool
        other.arity.accepts?(entry.arity.required) || entry.arity.accepts?(other.arity.required)
      end

      private def each_related_owner(owner : Index::Owner, & : Index::Owner ->) : Nil
        yield owner
        return unless owner.is_a?(Index::Identity)

        chain = @types_index.ancestors(owner)
        chain.each { |above| yield above } unless chain.is_a?(Resolve::Unknown)
        @methods.types_below(owner).each { |below| yield below }
      end
    end
  end
end
