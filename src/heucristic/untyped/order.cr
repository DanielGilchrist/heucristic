require "../index/owner"
require "./gap"
require "./section"

module Heucristic
  module Untyped
    module Order
      extend self

      def rows(section : Section, gaps : Array(Gap)) : Array(Gap)
        return sorted(gaps) unless section.by_owner?

        by_owner(gaps).flat_map { |_, members| members }
      end

      def by_owner(gaps : Array(Gap)) : Array({Index::Owner, Array(Gap)})
        gaps.group_by(&.owner)
          .map { |owner, members| {owner, sorted(members)} }
          .sort_by! { |owner, members| {-members.sum(&.calls), owner_name(owner)} }
      end

      def sorted(gaps : Array(Gap)) : Array(Gap)
        gaps.sort_by { |gap| {-gap.calls, gap.label} }
      end

      def owner_name(owner : Index::Owner) : String
        case owner
        in Index::TopLevel then "top level"
        in Index::Identity then owner.name
        end
      end
    end
  end
end
