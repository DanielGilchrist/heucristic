require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  struct Int
  end

  struct Int32 < Int
  end

  module Iterator(T)
    def to_a : Array(T)
    end
  end

  struct Range(B, E)
    def step(by = 1, &) : Nil
    end

    def step(by = 1) : Iterator
    end
  end
  CR

describe Heucristic::Resolve::Receiver, "Range#step" do
  [
    SizedAs.new("d = (0...n).step(2).to_a; d.size", ["Array(Int32)"]),
    SizedAs.new("d = (0...n).step.to_a; d.size", ["Array(Int32)"]),
    SizedAs.new("d = (1.0..2.0).step(0.5).to_a; d.size", ["Array(Float64)"]),
    SizedAs.new("d = ('a'..'e').step(2).to_a; d.size", ["Array(Char)"]),
    SizedAs.new("d = (1..5).step(2) { }; d.size", ["Nil"]),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end

  it "does not guess when the step is of another type (crystal run: Array(Float64))" do
    size_receivers(PRELUDE, "d = (1..5).step(2.5).to_a; d.size")[0].should_not contain("Int32")
  end
end
