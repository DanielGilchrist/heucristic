require "../../spec_helper"
require "../../support/renamed"

private def every_way(source : String, name : String, expected : String, ways : Array(String)) : Nil
  ways.each do |way|
    before, _, after = way.partition('‸')
    at = source.index!(before + after) + before.size
    {way => renamed(source.insert(at, '‸'), name)}.should eq({way => expected})
  end
end

private SHAPE = <<-CR
  class Shape
    property size : Int32
    getter? ready : Bool = false
    class_property made = 0

    def initialize(@size : Int32)
      @@made += 1
      @ready = @size > 1
    end
  end

  class Square < Shape
    def area : Int32
      @size * size
    end
  end

  class Circle < Shape
    def size : Int32
      @size + 1
    end
  end

  class Other
    getter size : Int32 = 1
  end

  square = Square.new(size: 2)
  square.size = square.size + 1
  square.ready?
  Shape.made
  Other.new.size
  CR

private LIGHT = <<-CR
  enum Light
    Red
    DarkBlue

    def stop? : Bool
      red?
    end
  end

  def look(light : Light) : Int32
    case light
    in .red?       then 1
    in .dark_blue? then 2
    end
  end

  look(Light::Red)
  Light::DarkBlue.red?
  CR

describe Heucristic::Server::Loop, "renaming a property" do
  it "renames the variable, its accessors, their calls, overrides and named arguments" do
    head, tail = SHAPE.split("class Other")
    expected = head.gsub("size", "width") + "class Other" +
               tail.sub("size: 2", "width: 2").gsub("square.size", "square.width")
    ways = [
      "property ‸size", "initialize(‸@size", "‸@size * size", "@size * ‸size", "square.‸size =",
      "square.‸size + 1", "def ‸size",
    ]
    every_way(SHAPE, "width", expected, ways)
    every_way(SHAPE, "@width", expected, ["property ‸size"])
    every_way(SHAPE, "width=", expected, ["square.‸size ="])
  end

  it "keeps the question mark of a getter?" do
    expected = SHAPE.gsub("ready", "done")
    every_way(SHAPE, "done", expected, ["getter? ‸ready", "‸@ready", "square.‸ready?"])
    every_way(SHAPE, "done?", expected, ["getter? ‸ready", "square.‸ready?"])
  end

  it "renames a class property" do
    expected = SHAPE.gsub("made", "count")
    every_way(SHAPE, "count", expected, ["class_property ‸made", "‸@@made", "Shape.‸made"])
  end

  {
    "getter! size : Int32"       => "getter! width : Int32",
    "getter :size"               => "getter :width",
    "getter \"size\""            => "getter \"width\"",
    "getter size"                => "getter width",
    "property size = 1"          => "property width = 1",
    "getter(size : Int32) { 1 }" => "getter(width : Int32) { 1 }",
  }.each do |before, after|
    it "renames `#{before}`" do
      source = "class A\n  @size = 1\n  #{before}\nend\n\nA.new.size\nA.new.size?"
      source = source.rchop("\nA.new.size?") unless before.starts_with?("getter!")
      ways = ["A.new.‸size", "‸@size"]
      ways << "getter :‸size" if before == "getter :size"
      every_way(source, "width", source.gsub("size", "width"), ways)
      source.should contain(before)
      source.gsub("size", "width").should contain(after)
    end
  end

  it "leaves a written method beside the property alone" do
    writer = "  def size=(value : Int32)\n    @size = value\n  end\n"
    source = "class A\n  getter size = 1\n\n#{writer}end\n\nA.new.size"
    expected = source.gsub("size", "width").sub("width=(", "size=(")
    every_way(source, "width", expected, ["getter ‸size"])
  end

  it "renames a record's field with the arguments that set it" do
    source = "record Point, x : Int32\n\nPoint.new(x: 1).copy_with(x: 2).x"
    expected = "record Point, left : Int32\n\nPoint.new(left: 1).copy_with(left: 2).left"
    every_way(source, "left", expected, ["Point, ‸x", "2).‸x"])
  end

  it "renames an enum member with its question method" do
    red = LIGHT.gsub("Red", "Crimson").gsub("red?", "crimson?")
    every_way(LIGHT, "Crimson", red, ["  ‸Red\n", "Light::‸Red", "    ‸red?", "DarkBlue.‸red?"])
    every_way(LIGHT, "crimson?", red, ["DarkBlue.‸red?"])
    blue = LIGHT.gsub("DarkBlue", "LightBlue").gsub("dark_blue?", "light_blue?")
    every_way(LIGHT, "LightBlue", blue, ["  ‸DarkBlue\n", ".‸dark_blue?"])
    every_way(LIGHT, "light_blue?", blue, [".‸dark_blue?"])
  end

  it "renames the symbols that stand for an enum member, and no other symbol" do
    source = <<-CR_
      enum Light
        Red
        DarkBlue
      end

      record Lamp, light : Light = :red

      def shine(light : Light, mood : Symbol) : Light
        @light : Light = :red
        shine(:red, :red)
        shine(:dark_blue, mood: :red)
        [:red]
        Lamp.new(:red)
      end
      CR_
    expected = source.gsub("Red", "WarmRed").gsub(":red", ":warm_red")
      .sub(":warm_red)\n  shine(:dark", ":red)\n  shine(:dark")
      .sub("mood: :warm_red", "mood: :red").sub("[:warm_red]", "[:red]")
    ways = ["  ‸Red", "shine(:‸red", "Lamp.new(:‸red"]
    every_way(source, "WarmRed", expected, ways)
    every_way(source, "warm_red", expected, ways)
  end

  {
    "class A\n  delegate x, to: @a\nend\nA.new.‸x" => "x is delegated to @a",
    "record P, x : Int32\nP.new(1).‸clone"         => "a macro-generated def cannot be renamed",
    "lib C\n  fun go : Int32\nend\nC.‸go"          => "a C function cannot be renamed",
  }.each do |source, reason|
    it "refuses saying #{reason.inspect}" do
      renamed(source, "zz").should eq(reason)
    end
  end
end
