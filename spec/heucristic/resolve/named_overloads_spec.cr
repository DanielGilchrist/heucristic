require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Base
  end

  class Child < Base
  end

  class Page
  end

  struct Int64
  end

  enum Color
    Red
  end

  def base : Base
  end

  def go(to place : Base) : Int32
  end

  def go(to place : Page.class) : String
  end

  def go(to place : String, times : Int32 = 1) : Float64
  end

  def key(*, by : Int32) : Int32
  end

  def key(*, by : String) : String
  end

  def any(*, by : Int32) : Int32
  end

  def any(*, by) : String
  end

  def low(*, by : Child) : Int32
  end

  def low(*, by : Base) : String
  end

  def cast(*, by : Int64) : Int32
  end

  def cast(*, by : String) : String
  end

  def shade(*, by : Color) : Int32
  end

  def shade(*, by : String) : String
  end

  def split : Int32 | String
  end

  def mystery
  end
  CR

describe Heucristic::Resolve::Receiver, "overloads told apart by a named argument" do
  [
    SizedAs.new("d = go(to: Child.new); d.size", ["Int32"]),
    SizedAs.new("d = go(to: Page); d.size", ["String"]),
    SizedAs.new(%(d = go(to: "s", times: 2); d.size), ["Float64"]),
    SizedAs.new("d = key(by: 1); d.size", ["Int32"]),
    SizedAs.new(%(d = key(by: "s"); d.size), ["String"]),
    SizedAs.new("d = cast(by: 1); d.size", ["Int32"]),
    SizedAs.new("d = shade(by: :red); d.size", ["Int32"]),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end

  {"key(by: split)", "any(by: split)", "low(by: base)"}.each do |call|
    it "keeps both overloads for `#{call}` (crystal run: Int32 | String)" do
      size_receivers(PRELUDE, "d = #{call}; d.size")[0].should contain("2 overloads")
    end
  end

  it "keeps both overloads when nothing states the type of the named argument" do
    size_receivers(PRELUDE, "d = key(by: mystery); d.size")[0].should contain("2 overloads")
  end
end
