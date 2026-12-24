require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Object
  end
  class Reference < Object
  end
  struct Int32
  end
  class String < Reference
  end
  module Many(T)
  end
  class Bag(T) < Reference
    include Many(T)
    def initialize(value : T)
    end
  end
  class Ints < Bag(Int32)
  end
  class Pair(A, B) < Reference
    include Many(B)
    def initialize(a : A, b : B)
    end
  end
  def many(x : Many(T)) : T forall T
  end
  def bag(x : Bag(T)) : T forall T
  end
  def itself_first(x : T | Bag(T)) : T forall T
  end
  def bag_first(x : Bag(T) | T) : T forall T
  end
  def many_first(x : Many(T) | T) : T forall T
  end
  def splat(*x : T) : T forall T
  end
  def after(y : U, *x : T) : T forall T, U
  end
  def packed(*x : *T) : T forall T
  end
  def options(**x : T) : T forall T
  end
  def mystery
  end
  CR

describe Heucristic::Resolve::Unify, "a free variable" do
  {
    "many(Bag.new(1))"          => "Int32",
    "many(Ints.new(1))"         => "Int32",
    %(many(Pair.new(1, "a")))   => "String",
    "bag(Ints.new(1))"          => "Int32",
    "itself_first(1)"           => "Int32",
    "itself_first(Bag.new(1))"  => "Bag(Int32)",
    "bag_first(Bag.new(1))"     => "Int32",
    "bag_first(1)"              => "Int32",
    %(many_first(Bag.new("a"))) => "String",
    "many_first(1)"             => "Int32",
    "splat(1)"                  => "Int32",
    "splat(1, 2)"               => "Int32",
    %(after("a", 1))            => "Int32",
    %(packed(1, "a"))           => "Tuple(Int32, String)",
    "options(k: 1)"             => "Int32",
  }.each do |call, type|
    it "types `#{call}` as #{type} (crystal run)" do
      size_receivers(PRELUDE, "d = #{call}; d.size").should eq([type])
    end
  end

  it "is unknown when the first of the values it is bound by is" do
    size_receivers(PRELUDE, "d = splat(mystery, 1); d.size").first.should start_with("unknown")
  end
end
