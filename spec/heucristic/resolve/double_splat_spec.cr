require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  struct Bool
  end

  struct NamedTuple
    def empty? : Bool
    end

    def [](key : Symbol)
    end
  end

  def taking(given : NamedTuple(a: Int32)) : Bool
  end

  def taking(given : Int32) : Char
  end
  CR

describe Heucristic::Resolve::Receiver, "a double splat parameter" do
  {
    "def pick(**opts)\n  opts.size\nend"                       => "NamedTuple",
    "def pick(**opts : Int32)\n  opts.size\nend"               => "NamedTuple",
    "def pick(a, *b, c, **opts)\n  opts.size\nend"             => "NamedTuple",
    "def pick(**opts)\n  gone = opts.empty?\n  gone.size\nend" => "Bool",
  }.each do |body, type|
    it "is a NamedTuple in `#{body}`" do
      top_level_receivers(PRELUDE, body).should eq([type])
    end
  end

  it "never says what it holds" do
    body = "def pick(**opts)\n  held = opts[:a]\n  held.size\nend"
    top_level_receivers(PRELUDE, body).first.should start_with("unknown (")
  end

  it "may be a NamedTuple with keys, so it still reaches a method that takes one" do
    body = "def pick(**opts)\n  held = taking(opts)\n  held.size\nend"
    top_level_receivers(PRELUDE, body).should eq(["Bool"])
  end
end
