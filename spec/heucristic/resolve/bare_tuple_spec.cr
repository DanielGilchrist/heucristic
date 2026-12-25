require "../../spec_helper"

private SOURCE = <<-CR
  struct Tuple(*T)
    def +(other : Tuple)
    end

    def reverse
    end
  end

  def run(bare : Tuple, pair : {Int32, String}) : Nil
    (bare + {1}).size
    ({1} + bare).size
    bare.reverse.size
    (pair + {1}).size
    pair.reverse.size
  end
  CR

private def typed(expression : String) : String
  line = SOURCE.lines.index!(&.strip.==("#{expression}.size"))
  receiver_at(SOURCE, line + 1, SOURCE.lines[line].rindex!("size") + 1)
end

describe Heucristic::Resolve::Receiver, "a Tuple with no element types" do
  {"(bare + {1})", "({1} + bare)", "bare.reverse"}.each do |expression|
    it "does not give `#{expression}` a size" do
      typed(expression).should start_with("unknown")
    end
  end

  it "types the same calls on a tuple of a known size (crystal run)" do
    typed("(pair + {1})").should eq("Tuple(Int32, String, Int32)")
    typed("pair.reverse").should eq("Tuple(String, Int32)")
  end
end
