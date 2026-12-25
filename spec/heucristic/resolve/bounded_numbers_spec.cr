require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  module Comparable(T)
    def clamp(range : Range)
    end

    def clamp(min, max)
    end
  end

  module Iterator(T)
    def first : T
    end
  end

  module Steppable
    def step(*, to limit = nil, by step, exclusive : Bool = false, &) : Nil
    end

    def step(*, to limit = nil, by step, exclusive : Bool = false)
    end
  end

  struct Range(B, E)
  end

  def span : Range
  end

  struct Number
    include Comparable(Number)
    include Steppable
  end

  struct Int < Number
  end

  struct Float < Number
  end

  struct Int32 < Int
    def +(other : Int32) : self
    end

    def -(other : Int32) : self
    end

    def +(other : Float64) : Float64
    end

  end

  struct Int64 < Int
  end

  struct UInt8 < Int
    def +(other : Int32) : self
    end

  end

  struct Float64 < Float
    def +(other : Int32) : self
    end

    def -(other : Float64) : Float64
    end

  end
  CR

private def typed(call : String) : String
  top_level_receivers(PRELUDE, "found = #{call}\nfound.size").first
end

describe Heucristic::Resolve::Receiver, "a number bounded or stepped by another" do
  {
    "1.clamp(2, 3)"                 => "Int32",
    "1_i64.clamp(1, 2)"             => "Int32 | Int64",
    "1_i64.clamp(1..2.5)"           => "Float64 | Int32 | Int64",
    "1_i64.clamp(nil, 2)"           => "Int32 | Int64",
    "1_i64.clamp(1..nil)"           => "Int32 | Int64",
    "1_i64.clamp(nil, nil)"         => "Int64",
    "1_u8.step(to: 5, by: 1).first" => "UInt8",
    "1.5.step(to: 5, by: 1).first"  => "Float64",
    "1.step(to: 5, by: 1) { }"      => "Nil",
    "1.step(to: 5, by: 0.5).first"  => "Float64",
  }.each do |call, type|
    it "types `#{call}` as #{type} (crystal run)" do
      typed(call).should eq(type)
    end
  end

  [
    "1.clamp(missing, 2)",
    "1.clamp(missing)",
    "1.clamp(span)",
    "1.step(to: 5, by: missing)",
  ].each do |call|
    it "gives `#{call}` no type" do
      typed(call).should start_with("unknown (")
    end
  end
end
