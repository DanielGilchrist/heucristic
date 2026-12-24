require "../../spec_helper"

private SOURCE = <<-CR
  module Drawable
    abstract def draw(size : Int32) : String
  end

  abstract class Shape
    abstract def area : Int32

    def name : String
      "shape"
    end
  end

  class Circle < Shape
    include Drawable

    def area : Int32
      1
    end

    def draw(size : Int32) : String
      "o"
    end

    def draw : String
      "none"
    end
  end

  class Square < Shape
    def area : Int32
      2
    end

    def name : String
      "square"
    end
  end

  alias Either = Circle | Square

  def use(shape : Shape, drawn : Drawable, either : Either, maybe : Square?) : Shape
    shape.area
    drawn.draw(1)
    either
    maybe
    shape.name
    unknown = missing(1)
    unknown
    shape
  end

  abstract class Lone
    abstract def wait : Nil
  end

  def linger(lone : Lone) : Nil
    lone.wait
  end

  struct Nil
  end

  class Tiny < Square
    def self.area : Int32
      3
    end
  end
  CR

private def lines_of(response : Heucristic::Protocol::Response) : Array(Int32)
  found = response.result.try(&.as_a?) || Array(JSON::Any).new
  found.map(&.["range"]["start"]["line"].as_i).sort!
end

private def at(text : String, inside : String) : {Int32, Int32}
  line = SOURCE.lines.index!(&.includes?(text))
  {line, SOURCE.lines[line].index!(inside)}
end

describe Heucristic::Server::Loop, "go to implementation" do
  {
    {"abstract def draw", "draw"}  => [19],
    {"abstract def area", "area"}  => [15, 29],
    {"def name", "name"}           => [7, 33],
    {"abstract class Shape", "Sh"} => [12, 28, 62],
    {"module Drawable", "Draw"}    => [12],
    {"shape.area", "area"}         => [15, 29],
    {"drawn.draw(1)", "draw("}     => [19],
    {"shape.name", "name"}         => [7, 33],
    {"abstract def wait", "wait"}  => Array(Int32).new,
    {"lone.wait", "wait"}          => Array(Int32).new,
    {"missing(1)", "missing"}      => Array(Int32).new,
  }.each do |(text, inside), expected|
    it "goes from `#{inside}` in `#{text}` to lines #{expected}" do
      with_document(SOURCE) do |client|
        lines_of(client.implementation(DOCUMENT_URI, *at(text, inside))).should eq(expected)
      end
    end
  end
end

describe Heucristic::Server::Loop, "go to type definition" do
  {
    {"  shape.area", "shape"}  => [4],
    {"  maybe", "maybe"}       => [28],
    {"  either", "either"}     => [12, 28],
    {"alias Either", "Either"} => [12, 28],
    {"def use", "use"}         => [4],
    {"  unknown", "unknown"}   => Array(Int32).new,
    {"class Circle", "Circle"} => [12],
  }.each do |(text, inside), expected|
    it "goes from `#{inside}` in `#{text.strip}` to lines #{expected}" do
      with_document(SOURCE) do |client|
        lines_of(client.type_definition(DOCUMENT_URI, *at(text, inside))).should eq(expected)
      end
    end
  end
end
