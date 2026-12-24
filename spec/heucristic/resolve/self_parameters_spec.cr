require "../../spec_helper"

private TYPES = <<-CR
  class Object
  end
  class Reference < Object
  end
  class String < Reference
  end
  struct Int32
  end
  class Parent
    def self.g(other : self) : Int32
      1
    end
    def self.g(other) : String
      "a"
    end
    def initialize
    end
    def initialize(other : self)
    end
    def f(other : self) : Int32
      1
    end
    def f(other) : String
      "a"
    end
  end
  module Marked
  end
  class Child < Parent
    include Marked
  end
  class Pair < Parent
    def both(first : Int32, second : self) : Int32
    end
    def both(first : Int32, second) : String
    end
    def initialize(other : self)
    end
    def initialize(other)
    end
  end
  class Twin < Pair
  end
  class Other < Pair
  end
  class Sibling < Parent
  end
  class Base
    def f(other : self) : Int32
    end
    def f(other) : String
    end
    def self.g(other : self) : Int32
    end
    def self.g(other) : String
    end
  end
  class Beside < Base
  end
  class Over < Base
    def f(other : Beside)
      super(other).size
    end
    def self.g(other : Beside)
      super(other).size
    end
  end
  module Same
    def like(other : self) : Int32
      1
    end
    def like(other) : String
      "a"
    end
  end
  class Left
    include Same
  end
  class Right
    include Same
  end
  abstract class Shape
    include Same
  end
  class Square < Shape
  end
  class Circle < Shape
  end
  CR

describe Heucristic::Resolve::Methods, "a parameter restricted to self" do
  {
    {"Child.new.f(Sibling.new)", "String"},
    {"Child.new.f(Child.new)", "Int32"},
    {"Sibling.new.f(Child.new)", "String"},
    {"Child.g(Sibling.new)", "String"},
    {"Child.g(Child.new)", "Int32"},
    {"Parent.g(Child.new)", "Int32"},
    {"Parent.new.f(Sibling.new)", "Int32"},
    {"Child.new(Child.new)", "Child"},
    {"Left.new.like(Right.new)", "String"},
    {"Left.new.like(Left.new)", "Int32"},
    {"(rand < 2 ? Left.new : Right.new).like(Left.new)", "Int32 | String"},
    {"Square.new.like(Circle.new)", "String"},
    {"Twin.new(1).both(1, Other.new(1))", "String"},
    {"Twin.new(1).both(1, Twin.new(1))", "Int32"},
  }.each do |call, type|
    it "types #{call} as #{type} (crystal run)" do
      receiver_of_size("#{TYPES}\n(#{call}).size", "(#{call}).size").should eq(type)
    end
  end

  it "reads self as the parent type in a call to super (crystal run)" do
    lines = TYPES.lines.map_with_index { |line, index| {line, index} }
    supers = lines.select(&.[0].includes?("super(other).size"))
    types = supers.map { |line, index| receiver_at(TYPES, index + 1, line.index!("size") + 1) }
    types.should eq(["Int32", "Int32"])
  end

  {
    {"Twin", "new", "Other", ["_"]},
    {"Twin", "new", "Twin", ["self"]},
    {"Marked", "f", "Sibling", ["_"]},
    {"Marked", "f", "Child", ["self"]},
  }.each do |receiver, name, argument, restrictions|
    it "finds #{name} of #{receiver} taking #{restrictions} for a #{argument} (crystal tool)" do
      tree = Heucristic::Syntax.parse(TYPES, "a.cr")
      raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

      workspace = Heucristic::Index::Workspace.new
      text = Heucristic::Document::Text.new(TYPES)
      workspace.update(Heucristic::Index::Collector.collect("a.cr", text, tree, SPEC_CRYSTAL))
      types = Heucristic::Resolve::Types.new(workspace)
      type = type_ref(receiver)
      type = Heucristic::Resolve::MetaRef.new(type) if name == "new"
      call = call_shape(
        name, 1, false, [type_ref(argument)] of Heucristic::Resolve::Resolution
      )
      found = Heucristic::Resolve::Methods.new(workspace, types).lookup(type, call)
      found.map { |entry| entry.takes_self? ? "self" : "_" }.should eq(restrictions)
    end
  end
end
