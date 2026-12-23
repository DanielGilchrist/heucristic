require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  module Enumerable(T)
    def each_with_index(offset = 0, &) : Nil
    end

    def zip(*others, &) : Nil
    end
  end

  class Plain
    include Enumerable(Int32)

    def each(& : Int32 ->) : Nil
    end
  end

  class Chained
    include Enumerable(Int32)

    def each(& : Int32 ->) : self
    end
  end

  class Loose
    include Enumerable(Int32)

    def each(&)
      yield 1
    end
  end
  CR

describe Heucristic::Resolve::Receiver, "an Enumerable method that ends in each" do
  [
    SizedAs.new("d = Plain.new.each_with_index { }; d.size", ["Nil"]),
    SizedAs.new("d = Chained.new.each_with_index { }; d.size", ["Chained"]),
    SizedAs.new("d = Plain.new.zip([1]) { }; d.size", ["Nil"]),
    SizedAs.new("d = Chained.new.zip([1]) { }; d.size", ["Chained"]),
  ].each do |row|
    it "types `#{row.body}` as each does (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end

  it "is unknown when each does not say what it returns" do
    body = "d = Loose.new.each_with_index { }; d.size"
    size_receivers(PRELUDE, body)[0].should contain("Loose#each has no return type restriction")
  end
end
