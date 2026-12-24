require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Base
  end

  class Left < Base
  end

  class Right < Base
  end

  def pick : Base?
  end
  CR

describe Heucristic::Resolve::Receiver, "is_a? on both sides of an or" do
  [
    SizedAs.new("if (d = pick).is_a?(Left) || d.is_a?(Right); d.size; end", ["Left | Right"]),
    SizedAs.new(
      "if (d = pick).is_a?(Left) || d.is_a?(Right) || d.is_a?(Nil); d.size; end",
      ["Left | Nil | Right"]
    ),
    SizedAs.new(
      "if true && ((d = pick).is_a?(Left) || d.is_a?(Right)); d.size; end", ["Left | Right"]
    ),
    SizedAs.new("if (d = pick).is_a?(Left) || d.nil?; d.size; end", ["Left | Nil"]),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end
