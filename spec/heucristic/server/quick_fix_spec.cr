require "../../spec_helper"
require "../../support/project"

private def actions(client : LspClient, uri : String, line : Int32) : Array(JSON::Any)
  place = {"line" => line, "character" => 0}
  client.request(:code_action, {
    "textDocument" => {"uri" => uri},
    "range"        => {"start" => place, "end" => place},
    "context"      => {"diagnostics" => Array(String).new},
  }).result.try(&.as_a) || Array(JSON::Any).new
end

private def applied(source : String, action : JSON::Any) : String
  edit = action["edit"]["changes"].as_h.first_value[0]
  start = edit["range"]["start"]
  lines = source.lines(chomp: false)
  line = start["line"].as_i
  character = start["character"].as_i
  finish = edit["range"]["end"]
  finish["line"].as_i.should eq(line)
  after = lines[line][finish["character"].as_i..]
  lines[line] = lines[line][0, character] + edit["newText"].as_s + after
  lines.join
end

private def fixed(marked : String) : {String, String}?
  source = marked.delete('‸')
  line = marked[0, marked.index!('‸')].count('\n')
  found = nil
  with_project(source) do |client, uri|
    offered = actions(client, uri, line)
    offered.size.should be <= 1
    offered.first?.try do |action|
      found = {action["title"].as_s, applied(source, action)}
    end
  end
  found
end

private CORE = <<-CR
  class Object
  end

  class Reference < Object
  end

  struct Value < Object
  end

  struct Enum < Value
  end


  CR

private SHAPES = CORE + <<-CR
  enum Size
    Small
    ExtraLarge
  end

  class Item
  end

  module Shop
    class Item
    end

    abstract class Base(T)
      abstract def price(item : Item, *, tax : Float64 = 0.1) : Float64
      protected abstract def keep(value : T, &block : T -> Nil) : Array(T)
      abstract def again : self
    end
  end

  CR

describe Heucristic::Server::Loop, "quick fixes" do
  it "adds the missing members of an enum as predicates" do
    source = SHAPES + "def f(size : Size)\n  ‸case size\n  in .small? then 1\n  end\nend\n"
    title, text = fixed(source) || fail "nothing offered"
    title.should eq("Add the missing branches")
    text.should end_with("  in .small? then 1\n  in .extra_large?\n  end\nend\n")
  end

  it "adds the missing members of an enum as paths when the case is written with them" do
    source = SHAPES + "def f(size : Size)\n  ‸case size\n  in Size::Small then 1\n  end\nend\n"
    fixed(source).try(&.[1]).to_s.should contain("\n  in Size::ExtraLarge\n  end\n")
  end

  it "adds a branch for each missing type of a union" do
    source = SHAPES + <<-CR
      def f(value : Item | Shop::Item | Array(Int32) | Nil)
        x = ‸case value
            in Item then 1
            end
      end
      CR
    branches = "in Shop::Item\n      in Array(Int32)\n      in Nil\n      end\n"
    fixed(source).try(&.[1]).to_s.should contain(branches)
  end

  it "leaves a case written on one line alone" do
    fixed(SHAPES + "def f(size : Size)\n  ‸case size; in .small? then 1; end\nend\n").should be_nil
  end

  it "implements every missing abstract method with its written signature" do
    source = SHAPES + "‸class Fruit < Shop::Base(Int32)\n  getter x : Int32 = 1\nend\n"
    title, text = fixed(source) || fail "nothing offered"
    title.should eq("Implement the abstract methods")
    text.should end_with(<<-CR)
      class Fruit < Shop::Base(Int32)
        getter x : Int32 = 1

        def price(item : Shop::Item, *, tax : Float64 = 0.1) : Float64
        end

        protected def keep(value : Int32, &block : Int32 -> Nil) : Array(Int32)
        end

        def again : self
        end
      end

      CR
  end

  {
    "LIMIT"          => false,
    "Mode::Fast"     => false,
    "Shelf::LIMIT"   => true,
    "[Shelf::Mode]"  => true,
    "1"              => true,
    "::Shelf::LIMIT" => true,
    "Missing"        => false,
  }.each do |default, offered|
    it "#{offered ? "offers" : "does not offer"} a stub whose default is #{default}" do
      source = CORE + <<-CR
        LIMIT = 99

        module Shelf
          LIMIT = 3

          enum Mode
            Fast
          end

          abstract class Base
            abstract def go(n = #{default}) : Nil
          end
        end

        ‸class Leaf < Shelf::Base
        end

        CR
      fixed(source).nil?.should eq(!offered)
    end
  end

  it "fills an empty class without a leading blank line" do
    source = CORE + <<-CR
      abstract class Base
        abstract def go(n : Int32) : Nil
      end

      module Outer
        ‸class Leaf < Base
        end
      end

      CR
    fixed(source).should eq({"Implement the abstract method", source.delete('‸').sub(
      "Leaf < Base\n  end", "Leaf < Base\n    def go(n : Int32) : Nil\n    end\n  end"
    )})
  end

  {
    "‸def f\n  \"a\"\nend"                            => "def f : String\n",
    "‸def f()\n  1\nend"                              => "def f() : Int32\n",
    "‸def f(x : Int32, y = (1))\n  x\nend"            => "y = (1)) : Int32\n",
    "‸def f(x : Bool)\n  x ? 1 : \"a\"\nend"          => ": Int32 | String\n",
    "‸def f(x : Bool)\n  return if x\n  \"a\"\nend"   => ": String?\n",
    "‸def f(x : T) forall T\n  x\nend"                => "(x : T) : T forall T\n",
    "‸def f; 1; end"                                  => "def f : Int32; 1; end",
    "‸def f(\n  x : Int32,\n)\n  x\nend"              => ",\n) : Int32\n",
    "‸def f(x : Bool)\n  raise \"no\" if x\n  1\nend" => ": Int32\n",
    "class A\n  ‸def self.f\n    'a'\n  end\nend"     => "def self.f : Char\n",
  }.each do |source, expected|
    it "adds the return type in #{source.inspect}" do
      fixed(source).try(&.[1]).to_s.should contain(expected)
    end
  end

  {
    "‸def f(x)\n  x\nend", "‸def f : Int32\n  1\nend", "def f\n  ‸1\nend",
    "def g(x)\nend\n\n‸def f(x : Bool)\n  x ? 1 : g(1)\nend",
    "class A\n  ‸def initialize\n  end\nend", "abstract class A\n  ‸abstract def f\nend",
    "‸def f\n  yield\nend",
  }.each do |source|
    it "offers nothing for #{source.inspect}" do
      fixed(source).should be_nil
    end
  end

  it "offers nothing while the file does not parse" do
    with_document("def f\n  1\nend\n") do |client|
      actions(client, DOCUMENT_URI, 0).size.should eq(1)
      client.change(DOCUMENT_URI, 2, [{"text" => "def f\n  1\nend\n\ndef g(\n"}])
      actions(client, DOCUMENT_URI, 0).should be_empty
    end
  end
end

private ORDER = CORE + <<-CR
  struct Int32 < Value
  end

  class Order
    def total(tip : Int32) : Int32
      tip
    end

    def count : Int32
      1
    end

    def label=(label : Int32) : Int32
      label
    end

    def __hidden : Int32
      1
    end

    private def secrets : Int32
      1
    end
  end

  def receipt(order : Order) : Nil
  end

  CR

describe Heucristic::Server::Loop, "the quick fix for a misspelled name" do
  {
    "def f(order : Order) : Nil\n  ‸order.totl(1)\nend\n"    => "  order.total(1)\n",
    "def f(order : Order) : Nil\n  ‸order.labl = 1\nend\n"   => "  order.label = 1\n",
    "def f(order : Order) : Nil\n  ‸recept(order)\nend\n"    => "  receipt(order)\n",
    "def f(order : Order) : Nil\n  ‸receipt(ordr)\nend\n"    => "  receipt(order)\n",
    "def f(order : Order) : Nil\n  ‸order.count.cont\nend\n" => nil,
    "def f(order : Order) : Nil\n  ‸order.secrts\nend\n"     => nil,
    "def f(order : Order) : Nil\n  ‸order.labl\nend\n"       => nil,
    "def f(order : Order) : Nil\n  ‸order.__hiden\nend\n"    => nil,
    "def f(order : Order) : Nil\n  ‸order.price\nend\n"      => nil,
    "def f(order : Order) : Nil\n  ‸order + 1\nend\n"        => nil,
  }.each do |source, expected|
    it "#{expected ? "corrects" : "offers nothing for"} #{source.lines[1].inspect}" do
      changed = fixed(ORDER + source)
      if expected
        changed.try(&.[1]).to_s.should contain(expected)
        changed.try(&.[0]).to_s.should start_with("Change to `")
      else
        changed.should be_nil
      end
    end
  end
end
