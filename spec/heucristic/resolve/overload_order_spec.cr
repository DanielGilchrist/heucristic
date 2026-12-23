require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  module Wide
  end

  module Narrow
    include Wide
  end

  class Base
    include Wide
  end

  class Child < Base
    include Narrow
  end

  class Apart
    include Wide
  end

  class Mystery
    include Missing
  end

  def base : Base
  end

  def either : Base | Apart
  end

  def wide : Wide
  end

  def class_first(x : Base) : Char
  end

  def class_first(x : Wide) : Int32
  end

  def class_last(x : Wide) : Int32
  end

  def class_last(x : Base) : Char
  end

  def module_first(x : Narrow) : Char
  end

  def module_first(x : Wide) : Int32
  end

  def crossed(x : Base, y : Wide) : Int32
  end

  def crossed(x : Wide, y : Base) : Char
  end

  def bare : Char
  end

  def bare(*, by = 1) : Int32
  end

  class Picker
    def pick(x : Child) : Char
    end

    def pick(x : Base) : Int32
    end
  end

  def untold(x : Mystery) : Char
  end

  def untold(x : Wide) : Int32
  end
  CR

describe Heucristic::Resolve::Receiver, "overloads that all accept the arguments" do
  [
    SizedAs.new("d = class_first(Child.new); d.size", ["Char"]),
    SizedAs.new("d = class_last(Child.new); d.size", ["Char"]),
    SizedAs.new("d = class_last(base); d.size", ["Char"]),
    SizedAs.new("d = class_last(either); d.size", ["Char | Int32"]),
    SizedAs.new("d = class_last(wide); d.size", ["Char | Int32"]),
    SizedAs.new("d = module_first(Child.new); d.size", ["Char"]),
    SizedAs.new("d = bare; d.size", ["Char"]),
    SizedAs.new("d = bare(by: 2); d.size", ["Int32"]),
  ].each do |row|
    it "types `#{row.body}` by the narrowest (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end

  it "keeps both when neither is narrower in every parameter" do
    body = "d = crossed(Child.new, Child.new); d.size"
    size_receivers(PRELUDE, body)[0].should contain("2 overloads of `crossed`")
  end

  it "does not choose when no overload takes the declared type (crystal build: no overload)" do
    body = "d = Picker.new.pick(wide); d.size"
    size_receivers(PRELUDE, body)[0].should contain("2 overloads of `pick`")
  end

  it "keeps both when the ancestry of the narrower type is unknown" do
    body = "d = untold(Mystery.new); d.size"
    size_receivers(PRELUDE, body)[0].should_not eq("Char")
  end
end
