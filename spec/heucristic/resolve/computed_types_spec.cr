require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  module Enumerable(T)
  end

  module Iterator(T)
    include Enumerable(T)
  end

  class Object
  end

  class Reference < Object
  end

  struct Value < Object
  end

  struct Int32 < Value
  end

  struct Char < Value
  end

  class String < Reference
  end

  class Array(T) < Reference
    include Enumerable(T)

    def flatten
    end

    def compact
    end
  end

  class Words < Array(String)
  end

  class Names < Array(String?)
  end

  class Ages < Hash(String, Int32?)
  end

  class Steps < Reference
    include Iterator(Int32)
  end

  struct NamedTuple(T) < Value
    def to_h
    end

    def fetch(key : Symbol | String, default_value)
    end

    def fetch(key : Symbol, &block)
    end
  end

  class Hash(K, V) < Reference
    def compact
    end

    def fetch(key, & : typeof(key) -> U) : V | U forall U
    end
  end

  def mixed : Hash(Int32 | String, Char)
  end

  def nested : Array(Int32 | Array(String | Array(Char)))
  end

  def flat : Array(Int32)
  end

  def stepped : Array(Int32 | Steps)
  end

  def gaps : Array(Nil)
  end

  def counted : Hash(String?, Int32 | Char | Nil)
  end

  def bare : Hash
  end

  def names : Names
  end

  def ages : Ages
  end

  def listed : Array(Words)
  end
  CR

private def size_of(call : String) : String
  receiver_of_size("#{PRELUDE}\ndef subject : Nil\n  #{call}.size\nend", "#{call}.size")
end

describe Heucristic::Resolve::Receiver, "a type computed from the receiver" do
  {
    {"nested.flatten", "Array(Int32 | String | Char)"},
    {"flat.flatten", "Array(Int32)"},
    {"flat.compact", "Array(Int32)"},
    {"gaps.compact", "Array(NoReturn)"},
    {"names.compact", "Array(String)"},
    {"ages.compact", "Hash(String, Int32)"},
    {"counted.compact", "Hash(String | Nil, Int32 | Char)"},
    {"{a: 1, b: 'c'}.to_h", "Hash(Symbol, Int32 | Char)"},
    {"{a: 1, b: 'c'}.fetch(:a, \"s\")", "Int32 | Char | String"},
  }.each do |(call, type)|
    it "types #{call} (crystal run): #{type}" do
      size_of(call).should eq(type)
    end
  end

  it "never says what a bare Hash holds once compacted" do
    size_of("bare.compact").should eq("Hash")
  end

  {"stepped", "listed"}.each do |values|
    it "leaves #{values}.flatten unknown, because it also unpacks iterators and subclasses" do
      size_of("#{values}.flatten").should start_with("unknown (")
    end
  end
end

describe Heucristic::Resolve::Receiver, "a block given the argument of its call" do
  [
    SizedAs.new("mixed.fetch(\"a\") { |k| k.size; 'c' }", ["String"]),
    SizedAs.new("mixed.fetch(1) { |k| k.size; 'c' }", ["Int32"]),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end
