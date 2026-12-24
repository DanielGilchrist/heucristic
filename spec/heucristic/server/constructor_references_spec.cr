require "../../spec_helper"

private SOURCE = <<-CR
  class Cup
    def initialize(@size : Int32)
    end

    def self.small : Cup
      new(1)
    end
  end

  class Mug < Cup
  end

  class Plate
    def initialize(@size : Int32)
    end
  end

  class Tray < Cup
    def initialize
    end
  end

  Cup.new(1)
  Mug.new(2)
  Plate.new(3)
  Tray.new
  (ARGV.empty? ? Plate : Cup).new(4)
  CR

private def constructor_lines(line : Int32, column : Int32) : Array(Int32)
  found = Array(Int32).new
  with_document(SOURCE) do |client|
    client.references(DOCUMENT_URI, line - 1, column - 1).result.try(&.as_a?).try &.each do |place|
      found << place["range"]["start"]["line"].as_i + 1
    end
  end
  found.sort!
end

describe Heucristic::Server::References do
  it "finds each call that runs a constructor, from the def or from a call" do
    constructor_lines(2, 7).should eq([6, 23, 24, 27])
    constructor_lines(23, 5).should eq([6, 23, 24, 27])
    constructor_lines(25, 7).should eq([25, 27])
    constructor_lines(26, 6).should eq([26])
  end

  it "says what calls pass to an untyped constructor parameter" do
    source = "class Cup\n  def initialize(size)\n    size\n  end\nend\nCup.new(1)\nCup.new(2)\n"
    with_document(source) do |client|
      text = hover_text(client.hover(DOCUMENT_URI, 2, 4)).to_s
      text.should contain("2 indexed calls to `Cup#initialize` pass `size`:")
    end
  end
end
