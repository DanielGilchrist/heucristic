require "../core_type"
require "../index/def"

module Heucristic
  module Resolve
    enum LabelledYield
      Key
      Value
      KeyAndValue
      Pair

      def self.of(entry : Index::Def) : LabelledYield?
        return unless entry.owner == CoreType::NamedTuple.identity && entry.receiver.instance?

        case entry.name
        when "each_key"    then Key
        when "each_value"  then Value
        when "each", "map" then KeyAndValue
        when "to_a"        then Pair
        end
      end
    end
  end
end
