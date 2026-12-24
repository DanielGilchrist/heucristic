require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Array(T)
    def includes?(value : T) : Bool
    end
  end

  class Kept
    property! one : Int32?
    property! two : Int32 | Nil | Char
  end

  def pick : Int32?
  end
  CR

describe Heucristic::Resolve::Receiver, "a case without a subject" do
  [
    SizedAs.new("x = pick\ncase\nwhen x\n  x.size\nelse\n  x.size\nend", ["Int32", "Nil"]),
    SizedAs.new("x = pick\ncase\nwhen x.nil? then return\nend\nx.size", ["Int32"]),
    SizedAs.new(
      "x = pick\ny = pick\ncase\nwhen x && y\n  x.size\nwhen y.nil?, x\n  x.size\nend",
      ["Int32", "Int32 | Nil"]
    ),
    SizedAs.new(
      "x = pick\ncase\nwhen z = x\n  z.size\nwhen x.nil?\n  x = 'a'\nelse\n  return\nend\nx.size",
      ["Int32", "Char | Int32"]
    ),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end

describe Heucristic::Resolve::Receiver, "a variable set by the receiver of a condition" do
  [
    SizedAs.new(
      "ran = nil\nif (ran ||= [1]).includes?(1)\n  ran.size\nend\nran.size",
      ["Array(Int32)", "Array(Int32)"]
    ),
    SizedAs.new("yield (ran = [1])\nran.size", ["Array(Int32)"]),
    SizedAs.new("ran = 'c'\nyield (ran = [1])\nran.size", ["Array(Int32)"]),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end

describe Heucristic::Resolve::Receiver, "a property! declared with a nilable type" do
  [
    SizedAs.new("Kept.new.one.size", ["Int32"]),
    SizedAs.new("Kept.new.two.size", ["Char | Int32"]),
    SizedAs.new("d = Kept.new.one?\nd.size", ["Int32 | Nil"]),
    SizedAs.new("d = Kept.new.two?\nd.size", ["Char | Int32 | Nil"]),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      top_level_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end
