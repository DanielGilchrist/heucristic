require "../../spec_helper"
require "../../support/renamed"

private FAMILY = <<-CR
  abstract class Shape
    @@made = 0
    @size : Int32

    def initialize(@size : Int32)
      @@made += 1
    end

    abstract def area : Int32

    def size=(@size : Int32)
    end
  end

  class Square < Shape
    def area : Int32
      @@made + @size * @size
    end

    def area(scale : Int32) : Int32
      scale
    end
  end

  class Other
    @size = 1

    def area : Int32
      @size
    end
  end

  square = Square.new(size: 2)
  square.size = 3
  square.area
  square.area(2)
  Other.new.area
  CR

private def from(text : String, name : String) : String
  renamed(FAMILY.insert(FAMILY.index!(text), '‸'), name)
end

describe Heucristic::Server::Loop, "rename" do
  it "renames an instance variable in every class that shares it, and its named arguments" do
    expected = FAMILY.gsub("@size", "@width").gsub("(size: 2)", "(width: 2)")
      .sub("  @width = 1\n", "  @size = 1\n").sub("    @width\n  end\nend", "    @size\n  end\nend")
    {"width", "@width"}.each do |name|
      from("@size : Int32\n", name).should eq(expected)
      from("@size * @size", name).should eq(expected)
    end
  end

  it "keeps both signs of a class variable" do
    expected = FAMILY.gsub("@@made", "@@built")
    from("@@made = 0", "built").should eq(expected)
    from("@@made +", "@@built").should eq(expected)
  end

  it "renames an abstract def with what implements it, but not another overload or class" do
    expected = FAMILY.sub("abstract def area", "abstract def surface")
      .sub("  def area : Int32\n    @@made", "  def surface : Int32\n    @@made")
      .sub("square.area\n", "square.surface\n")
    from("area : Int32\n\n", "surface").should eq(expected)
    from("area : Int32\n    @@made", "surface").should eq(expected)
    from("area\nsquare", "surface").should eq(expected)
  end

  it "renames a setter without touching its `=`" do
    expected = FAMILY.sub("def size=(", "def width=(").sub("square.size =", "square.width =")
    from("size=(", "width").should eq(expected)
    from("size = 3", "width=").should eq(expected)
  end

  {
    "class A\n  def ‸+(o : A) : A\n    o\n  end\nend" => "an operator cannot be renamed",
    "class A\n  def ‸initialize\n  end\nend\nA.new"   => "a constructor cannot be renamed",
    "class A\n  def initialize\n  end\nend\nA.‸new"   => "a constructor cannot be renamed",
    "class A\n  def f : self\n    ‸self\n  end\nend"  => "self cannot be renamed",
    "class A\n  def ‸f : Nil\n  end\nend\nA.new.f"    => "1x is not a valid name",
  }.each do |source, reason|
    it "refuses #{source.lines.find!(&.includes?('‸')).strip.inspect} saying #{reason.inspect}" do
      renamed(source, reason.starts_with?("1x") ? "1x" : "zz").should eq(reason)
    end
  end

  it "refuses while a file it would change does not parse" do
    with_document("def go : Nil\nend\n") do |client|
      other = "file:///tmp/heucristic-spec-empty/other.cr"
      client.open(other, "go\n")
      client.await_diagnostics
      client.rename(DOCUMENT_URI, 0, 5, "went").error.should be_nil
      client.change(other, 2, [{"text" => "\n)\ngo\n"}])
      client.await_diagnostics
      failure = client.rename(DOCUMENT_URI, 0, 5, "went").error
      failure.try(&.["message"].as_s).should eq(
        "other.cr does not parse, fix the syntax error first"
      )
    end
  end

  it "refuses a method the project overrides but does not own" do
    sources = Heucristic::CrystalEnv.source_paths("/tmp")
    fail("no source paths") unless sources.is_a?(Array(String))

    with_document("class Mine < Base\n  def go : Nil\n  end\nend\n") do |client|
      base = "class Base\n  def go : Nil\n  end\nend\n"
      client.open("file://#{sources.last}/heucristic_base.cr", base)
      client.await_diagnostics
      failure = client.rename(DOCUMENT_URI, 1, 7, "went").error
      failure.try(&.["message"].as_s).should eq("Base#go is declared outside this project")
    end
  end

  it "refuses a method when one call reaches it and a method outside the project" do
    sources = Heucristic::CrystalEnv.source_paths("/tmp")
    fail("no source paths") unless sources.is_a?(Array(String))

    mine = "class Mine\n  def go : Nil\n  end\nend\n"
    with_document("#{mine}(ARGV.empty? ? Mine.new : Other.new).go\n") do |client|
      other = mine.sub("Mine", "Other")
      client.open("file://#{sources.last}/heucristic_other.cr", other)
      client.await_diagnostics
      failure = client.rename(DOCUMENT_URI, 1, 7, "went").error
      failure.try(&.["message"].as_s).should eq("Other#go is declared outside this project")
    end
  end
end
