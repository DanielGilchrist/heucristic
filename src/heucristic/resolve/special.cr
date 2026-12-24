require "../index/def"
require "./special_lookup"

module Heucristic
  module Resolve
    enum Special
      ObjectClass
      EnumValue
      ArrayCompact
      ArrayFlatten
      ProcCall
      TupleFirst
      TupleLast
      TupleMap
      TupleReverse
      Dig
      DigOrNil
      NumberDivmod
      NamedTupleValues
      NamedTupleKeys
      NamedTupleToH
      NamedTupleFetch
      ShouldNot
      EnumerableZip
      EnumerableZipOrNil
      EnumerableToH
      EnumerableEachWithIndex
      EnumerableReject
      RangeStep
      EnumEach
      Loop

      def self.for(entry : Index::Def) : Special?
        SpecialLookup.find(entry)
      end
    end
  end
end
