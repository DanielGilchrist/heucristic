require "../../spec_helper"

private TYPES = <<-CR
  class Object
  end
  class Reference < Object
  end
  class Class
  end
  class String < Reference
  end
  struct Int32
  end
  struct Bool
  end
  class Parent
  end
  class Child < Parent
  end
  module Many(T)
  end
  module Listed(T)
    include Many(T)
  end
  class Bag(T)
    include Listed(T)
    def self.of(value : U) : Bag(U) forall U
      Bag(U).new
    end
  end
  class Ints < Bag(Int32)
  end
  module Named
  end
  module Deep
    include Named
  end
  class Extending
    extend Deep
  end
  class Under < Extending
  end
  enum Colour
    Red
  end
  CR

private ARGUMENTS = {
  "Bag.of(1)",
  %q(Bag.of("a")),
  "Bag.of(Child.new)",
  "Bag.of(Parent.new)",
  "Bag.of(Bag.of(1))",
  %q(Bag.of(Bag.of("a"))),
  "Ints.new",
  %q({1, "a"}),
  "{1, 2}",
  "{1}",
  "{Child.new}",
  %q({a: 1, b: "a"}),
  %q({b: "a", a: 1}),
  "{a: 1, b: 2}",
  "{a: 1}",
  "Bag(Int32)",
  "Bag(String)",
  "Ints",
  "Extending",
  "Under",
  "Child",
  "Bag.of(:red)",
}

private def generic(
  name : String,
  argument : String,
  bare : Bool = false,
  variadic : Bool = false,
) : Heucristic::Resolve::TypeRef
  arguments = [type_ref(argument)] of Heucristic::Resolve::Resolution
  arguments.clear if bare
  Heucristic::Resolve::TypeRef.new(
    public_type(name), arguments, bare: bare, variadic: variadic
  )
end

private def class_of(name : String) : Heucristic::Resolve::MetaRef
  Heucristic::Resolve::MetaRef.new(type_ref(name))
end

private def methods : Heucristic::Resolve::Methods
  tree = Heucristic::Syntax.parse(TYPES, "a.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  text = Heucristic::Document::Text.new(TYPES)
  workspace.update(Heucristic::Index::Collector.collect("a.cr", text, tree, SPEC_CRYSTAL))
  Heucristic::Resolve::Methods.new(workspace, Heucristic::Resolve::Types.new(workspace))
end

private alias Admission = Heucristic::Resolve::Admission

describe Heucristic::Resolve::Methods, "#admits? with generic arguments" do
  {
    {"a tuple of unknown size", generic("Tuple", "Int32"),
     generic("Tuple", "Int32", bare: true), Admission::Overload, true},
    {"a repeated element", generic("Tuple", "Int32"),
     generic("Tuple", "String", variadic: true), Admission::Overload, true},
    {"a tuple for a repeated element", generic("Tuple", "Int32", variadic: true),
     Heucristic::Resolve::TypeRef.of(:tuple, Array(Heucristic::Resolve::Resolution).new),
     Admission::Overload, true},
    {"a proc returning something else", generic("Proc", "Nil"),
     generic("Proc", "Int32"), Admission::Overload, true},
    {"other arguments when a finding depends on it", generic("Bag", "Int32"),
     generic("Bag", "String"), Admission::Check, true},
    {"other arguments of a value whose caller decides them", generic("Bag", "Int32"),
     generic("Bag", "String"), Admission::Assignment, true},
    {"a class whose subclass may extend the module", type_ref("Named"),
     class_of("Parent"), Admission::Subtype, true},
    {"a class that does not extend the module", type_ref("Named"),
     class_of("Parent"), Admission::Overload, false},
    {"a value that may be below", generic("Bag", "Int32"),
     generic("Many", "Int32"), Admission::Subtype, true},
    {"a value that cannot be below", generic("Bag", "Int32"),
     generic("Many", "String"), Admission::Subtype, false},
  }.each do |label, restriction, argument, admission, admitted|
    it "#{admitted ? "admits" : "refuses"} #{label}" do
      methods.admits?(restriction, argument, admission).should eq(admitted)
    end
  end
end

describe Heucristic::Resolve::Methods, "a generic parameter" do
  {
    {"Bag(Int32)", [
      "Bag.of(1)",
      "Ints.new",
    ]},
    {"Bag(Parent)", [
      "Bag.of(Child.new)",
      "Bag.of(Parent.new)",
    ]},
    {"Bag(Child)", [
      "Bag.of(Child.new)",
    ]},
    {"Many(Int32)", [
      "Bag.of(1)",
      "Ints.new",
    ]},
    {"Many(Parent)", [
      "Bag.of(Child.new)",
      "Bag.of(Parent.new)",
    ]},
    {"Bag(Int32 | String)", [
      "Bag.of(1)",
      %q(Bag.of("a")),
      "Ints.new",
    ]},
    {"Bag(Bag(Int32))", [
      "Bag.of(Bag.of(1))",
    ]},
    {"Bag(Many(Int32))", [
      "Bag.of(Bag.of(1))",
    ]},
    {"Bag(T)", [
      "Bag.of(1)",
      %q(Bag.of("a")),
      "Bag.of(Child.new)",
      "Bag.of(Parent.new)",
      "Bag.of(Bag.of(1))",
      %q(Bag.of(Bag.of("a"))),
      "Ints.new",
      "Bag.of(:red)",
    ]},
    {"Bag", [
      "Bag.of(1)",
      %q(Bag.of("a")),
      "Bag.of(Child.new)",
      "Bag.of(Parent.new)",
      "Bag.of(Bag.of(1))",
      %q(Bag.of(Bag.of("a"))),
      "Ints.new",
      "Bag.of(:red)",
    ]},
    {"Tuple(Int32, String)", [
      %q({1, "a"}),
    ]},
    {"Tuple(Parent)", [
      "{Child.new}",
    ]},
    {"NamedTuple(a: Int32, b: String)", [
      %q({a: 1, b: "a"}),
      %q({b: "a", a: 1}),
    ]},
    {"Bag(Int32).class", [
      "Bag(Int32)",
      "Ints",
    ]},
    {"Bag.class", [
      "Bag(Int32)",
      "Bag(String)",
      "Ints",
    ]},
    {"Named", [
      "Extending",
      "Under",
    ]},
    {"Int32 | Bag(Int32)", [
      "Bag.of(1)",
      "Ints.new",
    ]},
    {"Bag(Colour)", Array(String).new},
  }.each do |restriction, taken|
    it "takes only what #{restriction} does (crystal run)" do
      free = restriction.includes?("(T)") ? " forall T" : ""
      picks = <<-CR
        #{TYPES}
        def pick(x : #{restriction}) : Bool#{free}
        end
        def pick(x) : Nil
        end
        CR
      calls = ARGUMENTS.map_with_index do |given, index|
        "v#{index} = pick(#{given})\nv#{index}.size"
      end
      types = top_level_receivers(picks, calls.join('\n'))
      types.uniq.sort!.should eq(taken.empty? ? ["Nil"] : ["Bool", "Nil"])
      ARGUMENTS.zip(types).select(&.[1].==("Bool")).map(&.[0]).to_a.should eq(taken)
    end
  end
end

describe Heucristic::Resolve::Methods, "an alias that contains itself" do
  it "is taken where it is named and where it is written out (crystal run)" do
    source = <<-CR
      #{TYPES}
      alias Tree = String | Bag(Tree)
      def pick(x : Bag(Tree)) : Bool
      end
      def pick(x) : Nil
      end
      CR
    body = <<-CR
      a = pick(Bag(Tree).new)
      a.size
      b = pick(Bag(String | Bag(Tree)).new)
      b.size
      CR
    top_level_receivers(source, body).should eq(["Bool", "Bool"])
  end
end
