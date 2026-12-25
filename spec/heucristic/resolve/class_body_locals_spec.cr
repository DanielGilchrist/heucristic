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

describe Heucristic::Resolve::Receiver, "a local a file shares with its type bodies" do
  [
    SizedAs.new(
      "class Secret\n  getter reloader = Counting.new\nend\n" \
      "reloader = Recording.new\nreloader.size",
      ["Recording"]
    ),
    SizedAs.new(
      "reloader = Recording.new\nclass Secret\n" \
      "  reloader = Counting.new\n  reloader.size\nend\nreloader.size",
      ["Counting", "Counting"]
    ),
    SizedAs.new(
      "reloader = Recording.new\nclass Secret\n  reloader.size\n" \
      "  getter reloader = Counting.new\nend\nreloader.size",
      ["Recording", "Recording"]
    ),
    SizedAs.new(
      "module Secret\n  reloader = Counting.new\n  reloader.size\nend\n" \
      "module Other\n  reloader.size\n  reloader = Recording.new\n" \
      "  reloader.size\nend\nreloader.size",
      ["Counting", "Counting", "Recording", "Recording"]
    ),
    SizedAs.new(
      "class Secret\n  class Inner\n    reloader = Counting.new\n" \
      "  end\n  reloader.size\nend\nreloader.size",
      ["Counting", "Counting"]
    ),
    SizedAs.new(
      "reloader = Recording.new\nclass Secret\n" \
      "  [1].each { reloader = Counting.new }\n  reloader.size\nend\n" \
      "reloader.size",
      ["Counting | Recording", "Counting | Recording"]
    ),
    SizedAs.new(
      "reloader = Recording.new\nclass Secret\n  def self.go\n" \
      "    reloader = Counting.new\n    reloader.size\n  end\n  go\n" \
      "end\nreloader.size",
      ["Counting", "Recording"]
    ),
    SizedAs.new(
      "record Point, reloader : Int32\nreloader = Recording.new\n" \
      "reloader.size",
      ["Recording"]
    ),
    SizedAs.new(
      "reloader = nil\nclass Secret\n" \
      "  reloader = Counting.new if ENV[\"Q\"]?\nend\nreloader.size",
      ["Counting | Nil"]
    ),
    SizedAs.new(
      "reloader = Recording.new\nclass Secret\n  swap = -> { reloader = Counting.new }\n" \
      "  swap.call\nend\nreloader.size",
      ["Counting | Recording"]
    ),
    SizedAs.new(
      "record Point, reloader : Int32\nreloader = Recording.new if ENV[\"Q\"]?\n" \
      "reloader.size",
      ["Nil | Recording"]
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
