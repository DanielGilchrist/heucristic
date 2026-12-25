require "../index/def"
require "../index/owner"
require "./special"
require "./special_key"

module Heucristic
  module Resolve
    module SpecialLookup
      PAIRS = {
        {SpecialKey.new("Object", :instance, "class"), Special::ObjectClass},
        {SpecialKey.new("Enum", :instance, "value"), Special::EnumValue},
        {SpecialKey.new("Array", :instance, "compact"), Special::ArrayCompact},
        {SpecialKey.new("Hash", :instance, "compact"), Special::HashCompact},
        {SpecialKey.new("Array", :instance, "flatten"), Special::ArrayFlatten},
        {SpecialKey.new("Proc", :instance, "call"), Special::ProcCall},
        {SpecialKey.new("Tuple", :instance, "first"), Special::TupleFirst},
        {SpecialKey.new("Tuple", :instance, "last"), Special::TupleLast},
        {SpecialKey.new("Tuple", :instance, "first?"), Special::TupleFirst},
        {SpecialKey.new("Tuple", :instance, "last?"), Special::TupleLast},
        {SpecialKey.new("Tuple", :instance, "map"), Special::TupleMap},
        {SpecialKey.new("Tuple", :instance, "reverse"), Special::TupleReverse},
        {SpecialKey.new("Tuple", :instance, "+"), Special::TuplePlus},
        {SpecialKey.new("Indexable", :instance, "dig"), Special::Dig},
        {SpecialKey.new("Indexable", :instance, "dig?"), Special::DigOrNil},
        {SpecialKey.new("Hash", :instance, "dig"), Special::Dig},
        {SpecialKey.new("Hash", :instance, "dig?"), Special::DigOrNil},
        {SpecialKey.new("Number", :instance, "divmod"), Special::NumberDivmod},
        {SpecialKey.new("Random", :instance, "rand"), Special::RandomRand},
        {SpecialKey.new("Random", :metaclass, "rand"), Special::RandomRand},
        {SpecialKey.new(Index::TopLevel.new, :instance, "rand"), Special::RandomRand},
        {SpecialKey.new("NamedTuple", :instance, "values"), Special::NamedTupleValues},
        {SpecialKey.new("NamedTuple", :instance, "keys"), Special::NamedTupleKeys},
        {SpecialKey.new("NamedTuple", :instance, "to_h"), Special::NamedTupleToH},
        {SpecialKey.new("NamedTuple", :instance, "fetch"), Special::NamedTupleFetch},
        {SpecialKey.new("NamedTuple", :metaclass, "new"), Special::NamedTupleNew},
        {SpecialKey.new("Spec::ObjectExtensions", :instance, "should_not"), Special::ShouldNot},
        {SpecialKey.new("Enumerable", :instance, "zip"), Special::EnumerableZip},
        {SpecialKey.new("Enumerable", :instance, "zip?"), Special::EnumerableZipOrNil},
        {SpecialKey.new("Enumerable", :instance, "to_h"), Special::EnumerableToH},
        {
          SpecialKey.new("Enumerable", :instance, "each_with_index"),
          Special::EnumerableEachWithIndex,
        },
        {SpecialKey.new("Enumerable", :instance, "reject"), Special::EnumerableReject},
        {SpecialKey.new("Range", :instance, "step"), Special::RangeStep},
        {SpecialKey.new("Steppable", :instance, "step"), Special::SteppableStep},
        {SpecialKey.new("Comparable", :instance, "clamp"), Special::ComparableClamp},
        {SpecialKey.new("Enum", :metaclass, "each"), Special::EnumEach},
        {SpecialKey.new(Index::TopLevel.new, :instance, "loop"), Special::Loop},
      }

      BY_KEY = build

      def self.find(entry : Index::Def) : Special?
        BY_KEY[SpecialKey.new(entry.owner, entry.receiver, entry.name)]?
      end

      def self.build : Hash(SpecialKey, Special)
        by_key = Hash(SpecialKey, Special).new(initial_capacity: PAIRS.size)
        PAIRS.each { |(key, special)| by_key[key] = special }
        by_key
      end
    end
  end
end
