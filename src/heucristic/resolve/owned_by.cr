require "../index/def"
require "./methods"

module Heucristic
  module Resolve
    class OwnedBy
      @every_class : Bool
      @top_level : Bool?

      def initialize(
        @methods : Methods,
        @workspace : Index::Workspace,
        entries : Array(Index::Def),
      ) : Nil
        @owners = Set(Index::Identity).new
        @anywhere = false
        @extendable = false
        entries.each { |entry| own(entry) }
        @every_class = @methods.levels(CoreType::Class.identity).any? do |level|
          @owners.includes?(level)
        end
        @reached = Hash(Index::Identity, Bool).new
      end

      def reachable?(call : Crystal::Call, receiver : Resolved) : Bool
        return true if @anywhere || reachable?(receiver)

        call.obj.nil? && top_level?
      end

      private def reachable?(receiver : Resolved) : Bool
        case receiver
        in TypeRef, ProgramRef then reached?(receiver.identity)
        in UnionRef            then receiver.members.any? { |member| member?(member) }
        in TypeVar             then true
        in MetaRef
          of = receiver.of
          return true if @extendable || @every_class

          of.is_a?(TypeRef) ? reached?(of.identity) : true
        end
      end

      private def top_level? : Bool
        known = @top_level
        return known unless known.nil?

        @top_level = @methods.top_level_modules.any? { |included| reached?(included) }
      end

      private def own(entry : Index::Def) : Nil
        owner = entry.owner
        case owner
        in Index::TopLevel then @anywhere = true
        in Index::Identity
          @owners << owner
          @extendable ||= entry.receiver.instance? && @workspace.module?(owner)
        end
      end

      private def member?(member : Resolution) : Bool
        member.is_a?(Unknown) || reachable?(member)
      end

      private def reached?(type : Index::Identity) : Bool
        @reached.fetch(type) { @reached[type] = searched?(type) }
      end

      private def searched?(type : Index::Identity) : Bool
        return true if owned?(type)

        @methods.each_below(type) { |below| return true if owned?(below) }
        false
      end

      private def owned?(type : Index::Identity) : Bool
        @methods.levels(type).any? { |level| @owners.includes?(level) }
      end
    end
  end
end
