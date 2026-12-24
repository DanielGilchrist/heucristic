require "../../spec_helper"

private SOURCE = <<-CR
  class Object
  end
  class Reference < Object
  end
  class String < Reference
  end
  module Tools
    def self.make(value : Char) : Int32
    end
    def self.make(value : String) : Int32
    end
    def self.new(value : Int32) : Char
    end
  end
  module Kit
    include Tools
  end
  class Plain
    include Tools
  end
  class Below < Plain
  end
  class Maker
    def self.make(value : String) : Bool
    end
  end
  class Both < Maker
    include Tools
  end
  class Open
    def self.make(value) : Bool
    end
  end
  class Between < Open
    include Tools
  end
  class Split
    def self.make(value : Char) : Bool
    end
    def self.make(value : String) : Int32
    end
  end
  class Apart < Split
    include Tools
  end
  class Built
    include Tools
    def initialize(name : String)
    end
  end
  CR

private def methods : Heucristic::Resolve::Methods
  tree = Heucristic::Syntax.parse(SOURCE, "a.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  text = Heucristic::Document::Text.new(SOURCE)
  workspace.update(Heucristic::Index::Collector.collect("a.cr", text, tree, SPEC_CRYSTAL))
  Heucristic::Resolve::Methods.new(workspace, Heucristic::Resolve::Types.new(workspace))
end

private def class_of(name : String) : Heucristic::Resolve::MetaRef
  Heucristic::Resolve::MetaRef.new(type_ref(name))
end

private def owners(defs : Array(Heucristic::Index::Def)) : Array(String)
  defs.map(&.owner.to_s).uniq!
end

private def passing(
  name : String,
  type : Heucristic::Resolve::Resolution,
) : Heucristic::Resolve::Methods::CallShape
  call_shape(name, 1, false, [type] of Heucristic::Resolve::Resolution)
end

private EITHER = Heucristic::Resolve::UnionRef.new(
  [type_ref("Char"), type_ref("String")] of Heucristic::Resolve::Resolution
)

describe Heucristic::Resolve::Methods, "class methods of an included module" do
  {
    {"Tools", ["Tools"]},
    {"Kit", Array(String).new},
    {"Plain", Array(String).new},
    {"Below", Array(String).new},
    {"Both", ["Maker"]},
    {"Between", ["Open"]},
    {"Apart", ["Split"]},
  }.each do |name, expected|
    it "finds make on #{name} in #{expected} (crystal build)" do
      found = methods
      owners(found.named_on(class_of(name), "make")).should eq(expected)
      owners(found.lookup(class_of(name), passing("make", type_ref("String")))).should eq(expected)
      owners(found.candidates(class_of(name)).select(&.name.==("make"))).should eq(expected)
      owners(found.overloads(class_of(name), passing("make", EITHER)).all).should eq(expected)
      shared = found.shared_levels([public_type(name)] of Heucristic::Index::Identity)
      owners(found.named_in(shared, "make", :metaclass, nil)).should eq(expected)
    end
  end

  it "does not reach the module for a subtype of the argument (crystal build)" do
    wide = passing("make", type_ref("Object"))
    owners(methods.overloads(class_of("Between"), wide).all).should eq(["Open"])
  end

  {
    {"Plain", "Tools"},
    {"Below", "Tools"},
    {"Built", "Built"},
  }.each do |name, expected|
    it "looks for the constructor of #{name} in #{expected} (crystal build)" do
      type = name == "Built" ? "String" : "Int32"
      found = methods.lookup(class_of(name), passing("new", type_ref(type)))
      owners(found).should eq([expected])
    end
  end

  it "keeps a constructor of the module when several subclasses are searched at once" do
    found = methods
    shared = found.shared_levels([public_type("Plain")] of Heucristic::Index::Identity)
    owners(found.named_in(shared, "new", :metaclass, nil)).should eq(["Tools"])
    owners(found.named_on(class_of("Plain"), "new")).should contain("Tools")
    owners(found.candidates(class_of("Plain")).select(&.name.==("new"))).should contain("Tools")
  end
end
