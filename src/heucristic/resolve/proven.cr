require "../index/def"
require "../index/sites"
require "./passed"
require "./receiver"
require "./returned_values"

module Heucristic
  module Resolve
    class Proven < Receiver
      record Unproven

      @narrowed = Hash(Index::Def, Resolution | Unproven).new
      @entered = Array(Index::Def).new
      @passed = Hash(UInt64, Resolution).new

      def return_type(
        entry : Index::Def,
        receiver : Resolved,
        arguments : Array(Resolution) = Array(Resolution).new,
        site : Site = Site::NONE,
      ) : Resolution
        declared = super
        return declared unless declared.is_a?(UnionRef) && entry.return_type.is_a?(Syntax::Type)

        return TypeRef.of(:no_return) if @entered.last? == entry
        return declared if @entered.includes?(entry)

        found = @narrowed.fetch(entry) do
          @entered << entry
          proven = returned(entry, declared)
          @entered.pop
          @narrowed[entry] = proven
        end
        case found
        in Resolution then found
        in Unproven   then without_unpassed(entry, receiver, declared, arguments)
        end
      end

      def reaches_overrides?(site : Site) : Bool
        site.precision.exact?
      end

      private def from_parameter(
        name : String,
        definition : Crystal::Def?,
        context : Syntax::Context,
      ) : Resolution?
        declared = super
        return declared unless declared.is_a?(UnionRef) && definition && (path = context.path)
        parameter = definition.args.find(&.name.==(name))
        return declared unless parameter

        known = @passed[parameter.object_id]?
        return known if known

        @passed[parameter.object_id] = declared
        passed = Passed.new(@workspace, @methods, self)
        outside = within(declared, passed.to(parameter, definition, path, :outside))
        return declared if outside.empty?

        narrowed = @unions.union(outside)
        @passed[parameter.object_id] = narrowed
        inside = within(declared, passed.to(parameter, definition, path, :inside))
        return narrowed if (inside - outside).empty?

        @passed[parameter.object_id] = declared
      end

      private def within(
        declared : UnionRef,
        given : Array(Resolution) | Passed::Unseen,
      ) : Array(Resolution)
        case given
        in Passed::Unseen then declared.members
        in Array(Resolution)
          members = given.flat_map { |type| UnionRef.members_of(type) }
          return declared.members if members.any?(Unknown)

          declared.members.select { |allowed| members.any? { |one| overlap?(allowed, one) } }
        end
      end

      private def without_unpassed(
        entry : Index::Def,
        receiver : Resolved,
        declared : UnionRef,
        arguments : Array(Resolution),
      ) : Resolution
        unpassed = Array(Resolution).new
        arguments.each_with_index do |argument, index|
          next if argument.is_a?(Unknown)
          accepted = @methods.expected_at(entry, Syntax::PositionalSlot.new(index), receiver)
          next unless accepted.is_a?(UnionRef)

          unpassed.concat(accepted.members - UnionRef.members_of(argument))
        end
        kept = declared.members.reject { |member| unpassed.includes?(member) }
        kept.empty? ? declared : @unions.union(kept)
      end

      private def returned(entry : Index::Def, declared : UnionRef) : Resolution | Unproven
        owner = entry.owner
        return Unproven.new unless entry.free_vars.empty?
        return Unproven.new if owner.is_a?(Index::Identity) && !@types.type_vars_of(owner).empty?

        sites = @workspace.sites(entry.path)
        return Unproven.new unless sites

        definition = sites.defs.find { |site| written_at?(site, sites.text, entry) }
        return Unproven.new unless definition

        kept = Array(Resolution).new
        ReturnedValues.new(self).of(definition, sites).each do |value|
          UnionRef.members_of(value.type).each do |member|
            return Unproven.new if member.is_a?(Unknown)
            next if member.is_a?(TypeRef) && member.is?(:no_return)

            declared.members.each { |allowed| kept << allowed if overlap?(allowed, member) }
          end
        end
        kept.empty? ? declared : @unions.union(kept)
      end

      private def written_at?(
        site : Syntax::Uses::DefSite,
        text : Document::Text,
        entry : Index::Def,
      ) : Bool
        location = site.node.name_location
        return false unless location

        text.span_at(location, site.node.name.size) == entry.name_span
      end

      private def overlap?(allowed : Resolution, member : Resolution) : Bool
        return true unless allowed.is_a?(TypeRef) && member.is_a?(TypeRef)

        @methods.admits?(allowed, member) || @methods.admits?(member, allowed)
      end
    end
  end
end
