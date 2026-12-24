require "../index/entry"
require "../index/workspace"
require "../resolve/methods"
require "../resolve/types"
require "./references"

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

      def property? : Bool
        @defs.any?(&.origin.property?)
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
        related(entry).each { |other| add_def(other) }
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

      private def related(entry : Index::Def) : Array(Index::Def)
        found = Array(Index::Def).new
        owner = entry.owner
        return found unless owner.is_a?(Index::Identity)

        chain = @types_index.ancestors(owner)
        above = chain.is_a?(Resolve::Unknown) ? Array(Index::Identity).new : chain
        (above + @methods.types_below(owner)).each do |type|
          @workspace.each_named(entry.name, type) do |other|
            next unless other.receiver == entry.receiver

            overlap = other.arity.accepts?(entry.arity.required) ||
                      entry.arity.accepts?(other.arity.required)
            found << other if overlap
          end
        end
        found
      end
    end
  end
end
