require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Base
  end

  class Below < Base
  end

  class Held
    property base : Base?
    property wide : Int64 = 0_i64

    def text=(value : Int32) : String
    end
  end
  CR

describe Heucristic::Resolve::Receiver, "the value of a setter call" do
  [
    SizedAs.new("d = Held.new.base = Base.new; d.size", ["Base"]),
    SizedAs.new("d = Held.new.base = Below.new; d.size", ["Below"]),
    SizedAs.new("d = Held.new.base = nil; d.size", ["Nil"]),
    SizedAs.new("d = Held.new.wide = 1; d.size", ["Int64"]),
    SizedAs.new("d = Held.new.text = 1; d.size", ["String"]),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end
