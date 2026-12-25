require "../index/def"
require "./special_lookup"

module Heucristic
  module Resolve
    enum Special
      ObjectClass
      EnumValue
      ArrayCompact
      HashCompact
      ArrayFlatten
      ProcCall
      TupleFirst
      TupleLast
      TupleMap
      TupleReverse
      TuplePlus
      Dig
      DigOrNil
      NumberDivmod
      RandomRand
      NamedTupleValues
      NamedTupleKeys
      NamedTupleToH
      NamedTupleFetch
      NamedTupleNew
      ShouldNot
      EnumerableZip
      EnumerableZipOrNil
      EnumerableToH
      EnumerableEachWithIndex
      EnumerableReject
      RangeStep
      SteppableStep
      ComparableClamp
      EnumEach
      Loop

      def self.for(entry : Index::Def) : Special?
        SpecialLookup.find(entry)
      end
    end
  end
end
