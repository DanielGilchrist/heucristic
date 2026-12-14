require "../../spec_helper"

private def text(source : String) : Heucristic::Document::Text
  Heucristic::Document::Text.new(source)
end

private def position(line : Int32, character : Int32) : LSProtocol::Position
  LSProtocol::Position.new(line: line.to_u32, character: character.to_u32)
end

describe Heucristic::Document::Text do
  it "converts a position to a byte offset" do
    text("ab\ncd").offset(position(1, 1)).should eq(4)
  end

  it "counts astral characters as two utf16 units" do
    text("😀x").offset(position(0, 2)).should eq(4)
  end

  it "clamps a character past the end of the line" do
    text("ab\ncd").offset(position(0, 10)).should eq(2)
  end

  it "reports a line past the end of the document" do
    text("ab").offset(position(3, 0)).should be_a(Heucristic::Document::OutOfRange)
  end

  it "converts a position to a one based codepoint point" do
    text("é_x\n").point(position(0, 2)).should eq(Heucristic::Document::Point.new(1, 3))
  end

  it "converts a point back to a utf16 position" do
    converted = text("😀x").position(Heucristic::Document::Point.new(1, 2))
    converted.should be_a(LSProtocol::Position)
    coordinates = converted.as?(LSProtocol::Position).try { |value| {value.line, value.character} }
    coordinates.should eq({0_u32, 2_u32})
  end

  it "splices a replacement into the source" do
    text("hello world").splice(6, 11, "there").source.should eq("hello there")
  end

  it "handles crlf line endings" do
    text("ab\r\ncd").offset(position(1, 0)).should eq(4)
  end

  it "spans a location for a number of characters" do
    location = Crystal::Location.new(nil, 2, 2)
    span = text("ab\ncd").span_at(location, 2)
    span.should eq(Heucristic::Document::Span.new(1, 1, 1, 2))
  end

  it "has no span past the end of the text" do
    location = Crystal::Location.new(nil, 5, 1)
    text("ab\ncd").span_at(location, 2).should be_nil
  end

  it "converts positions, offsets and points without allocating" do
    converted = text("héllo 😀 world\nsecond line\n")
    at = position(0, 10)
    allocations { converted.offset(at) }.should eq(0)
    allocations { converted.point(at) }.should eq(0)
    allocations { converted.point_at(12) }.should eq(0)
  end

  it "allocates only the position it returns for a point" do
    converted = text("héllo 😀 world\nsecond line\n")
    point = Heucristic::Document::Point.new(1, 10)
    allocations { converted.position(point) }.should eq(1)
  end

  it "reads one line by index, without its line ending" do
    converted = text("ab\r\ncd\nef")
    converted.line?(0).should eq("ab")
    converted.line?(2).should eq("ef")
    converted.line?(3).should be_nil
    converted.line?(-1).should be_nil
    converted.line_count.should eq(3)
  end
end
