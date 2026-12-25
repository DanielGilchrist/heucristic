require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Plain
    def self.build
      allocate
    end
  end

  class Below < Plain
  end

  class Crate(T)
  end

  struct Point
  end

  abstract class Base
  end

  class Real < Base
  end

  enum Color
    Red
  end

  module Mod
  end

  class Own
    def self.allocate : Int32
      1
    end
  end

  class Under < Own
  end
  CR

describe Heucristic::Resolve::Receiver, "the compiler's own allocate" do
  {
    "Plain.allocate.size"                      => "Plain",
    "Below.allocate.size"                      => "Below",
    "Crate(Int32).allocate.size"               => "Crate(Int32)",
    "Point.allocate.size"                      => "Point",
    "Real.allocate.size"                       => "Real",
    "Color.allocate.size"                      => "Color",
    "Own.allocate.size"                        => "Int32",
    "Under.allocate.size"                      => "Under",
    "(rand > 2 ? Plain : Point).allocate.size" => "Plain | Point",
  }.each do |body, type|
    it "types `#{body}` as #{type} (crystal run)" do
      top_level_receivers(PRELUDE, body).should eq([type])
    end
  end

  {"Base.allocate", "Mod.allocate", "Crate.allocate", "Plain.allocate(1)"}.each do |call|
    it "gives `#{call}` no type, because the compiler rejects it" do
      top_level_receivers(PRELUDE, "made = #{call}\nmade.size").first.should start_with("unknown (")
    end
  end
end
