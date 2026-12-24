require "../index/def"
require "./resolution"

module Heucristic
  module Resolve
    class OverloadShape
      getter entry : Index::Def
      getter ordered : Array(Index::Parameter)
      getter options : Index::Parameter?
      getter required_names : Array(Index::Parameter)
      getter types : Hash(String, Resolution)
      getter? settled : Bool
      getter star_index : Int32
      getter? starred : Bool
      getter? keyworded : Bool

      def initialize(
        @entry : Index::Def,
        @types : Hash(String, Resolution),
        @settled : Bool,
      ) : Nil
        @ordered = entry.parameters.reject do |parameter|
          parameter.kind.double_splat? || parameter.kind.block?
        end
        @options = entry.parameters.find(&.kind.double_splat?)
        names = entry.parameters.select { |given| given.kind.keyword? && given.default.nil? }
        @required_names = names.sort_by(&.external_name)
        @star_index = entry.positional.size
        @keyworded = entry.parameters.any?(&.kind.keyword?)
        @starred = @keyworded || entry.parameters.any?(&.kind.splat?)
      end

      def splat : Index::Parameter?
        @ordered.find(&.kind.splat?)
      end

      def least : Int32
        return entry.arity.required unless entry.arity.splat

        optional = @ordered.index { |parameter| !parameter.default.nil? }
        least = optional || @ordered.size
        optional && optional < star_index ? least : least - 1
      end

      def takes_at_most?(count : Int32) : Bool
        !entry.arity.splat && star_index <= count
      end

      def most_with(other : OverloadShape) : Int32
        return Math.min(least, other.least) if starred? && other.starred?

        Math.min(star_index, other.star_index)
      end
    end
  end
end
