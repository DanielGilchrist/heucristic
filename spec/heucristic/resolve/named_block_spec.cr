require "../../spec_helper"
require "../../support/size_receivers"

private ROUTER = <<-CR
  class Router
    alias Handler = Int32 ->
    alias Pair = Int32, String -> Bool
    alias Packed = {Int32, String} -> Nil
    alias Again = Handler
    alias Mixed = {Char, Char}, String -> Nil

    def self.on(&block : Handler)
      block.call(1)
    end

    def pair(&block : Pair)
      block.call(1, "a")
    end

    def packed(&block : Packed)
      block.call({1, "a"})
    end

    def mixed(&block : Mixed)
      block.call({'a', 'b'}, "a")
    end

    def again(&block : Again)
      block.call(1)
    end

    def yielding(& : Handler)
      yield 1
    end

    def packing(& : Packed)
      yield({1, "a"})
    end

    def written(&block : Proc(Int32, String, Nil))
      block.call(1, "a")
    end
  end

  class Crate(T)
    def initialize(@value : T)
    end

    def each(&block : Proc(T, Nil))
      block.call(@value)
    end
  end
  CR

describe Heucristic::Resolve::BlockInputs, "with a block restricted by a name" do
  {
    "Router.on { |x| x.size }"                => "Int32",
    "Router.new.again { |x| x.size }"         => "Int32",
    "Router.new.yielding { |x| x.size }"      => "Int32",
    "Router.new.pair { |x| x.size; true }"    => "Int32",
    "Router.new.pair { |x, y| y.size; true }" => "String",
    "Router.new.packed { |x| x.size }"        => "Tuple(Int32, String)",
    "Router.new.packed { |x, y| y.size }"     => "String",
    "Router.new.packing { |x, y| y.size }"    => "String",
    "Router.new.written { |x, y| y.size }"    => "String",
    "Crate.new('c').each { |x| x.size }"      => "Char",
    "Router.new.mixed { |x, y| y.size }"      => "String",
  }.each do |body, type|
    it "types `#{body}` as #{type} (crystal run)" do
      top_level_receivers(ROUTER, body).should eq([type])
    end
  end

  [
    "Router.new.yielding { |x, y| y.size }",
    "Broken.new.each { |x| x.size }",
  ].each do |body|
    it "gives no type in `#{body}`, which the compiler rejects" do
      broken = "class Broken\n  def each(&block : Hash(Int32, String))\n  end\nend"
      top_level_receivers("#{ROUTER}\n#{broken}", body).first.should start_with("unknown")
    end
  end
end
