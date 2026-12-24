require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Counting
  end

  class Recording
  end

  class Outer
    class_getter mapping = "a"
    class_getter kept : String = "a"

    def self.fresh : Nil
      @@mapping = "b"
    end
  end
  CR

describe Heucristic::Resolve::Receiver, "a local beside a class that uses the same name" do
  [
    SizedAs.new(
      "class Secret\n  getter reloader = Counting.new\nend\n" \
      "reloader = Recording.new\nreloader.size", ["Recording"]
    ),
    SizedAs.new(
      "reloader = Recording.new\nclass Secret\n  reloader = Counting.new\n" \
      "  reloader.size\nend\nreloader.size", ["Counting", "Recording"]
    ),
    SizedAs.new(
      "module Secret\n  reloader = Counting.new\n  reloader.size\nend\n" \
      "module Other\n  reloader = Recording.new\n  reloader.size\nend", ["Counting", "Recording"]
    ),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      top_level_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end

describe Heucristic::Resolve::Receiver, "a class variable an accessor declares" do
  [
    SizedAs.new("class Outer\n  def self.f\n    @@mapping.size\n  end\nend", ["String"]),
    SizedAs.new("class Outer\n  def self.f\n    @@kept.size\n  end\nend", ["String"]),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      top_level_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end
