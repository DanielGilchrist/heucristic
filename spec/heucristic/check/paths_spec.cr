require "../../spec_helper"

private def undefined_constants(source : String) : Array(String)
  path = "/project/a.cr"
  text = Heucristic::Document::Text.new(source)
  tree = Heucristic::Syntax.parse(source, path)
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  workspace.update(Heucristic::Index::Collector.collect(path, text, tree, SPEC_CRYSTAL))
  types = Heucristic::Resolve::Types.new(workspace)
  methods = Heucristic::Resolve::Methods.new(workspace, types)
  receiver = Heucristic::Resolve::Receiver.new(
    workspace, Heucristic::Index::Shims.new, types, methods
  )
  settled = Heucristic::Check::Settled.new(
    workspace, types, methods.descendants, true, Set(String).new, Set{path}, "/project",
    Array(String).new
  )
  environment = Heucristic::Check::Environment.new(
    workspace, types, methods, receiver, settled, "/project"
  )
  findings = Array(Heucristic::Check::Finding).new
  sites = Heucristic::Index::Sites.of(path, text, tree, SPEC_CRYSTAL)
  workspace.update_sites(sites)
  Heucristic::Check::Paths.new(environment).run(sites, findings)
  findings.map(&.message)
end

describe Heucristic::Check::Paths, "an argument of a macro called on a type" do
  prelude = <<-CR
    class Object
    end

    class Reference < Object
    end

    class Base
      macro pick(*names)
      end
    end

    class Below < Base
    end

    class Apart
      def self.pick(*names) : Nil
      end
    end

    CR

  it "accepts a name only the macro reads, declared or inherited (crystal build: compiles)" do
    undefined_constants("#{prelude}Base.pick(A)\nBelow.pick(B)").should eq(Array(String).new)
  end

  it "still reports one passed to a method of the same name" do
    undefined_constants("#{prelude}Apart.pick(C)").should eq(["undefined constant C"])
  end
end

describe Heucristic::Check::Paths, "a name the compiler never looks up" do
  prelude = "class Object\nend\n\nclass Reference < Object\nend\n\n"

  {
    "NODES = {A, B}"                                                 => 0,
    "NODES = {A}\nNODES.size"                                        => 1,
    "class One\n  NODES = {A}\nend\n\nclass Two\n  NODES = {B}\nend" => 0,
    "class Box(T)\n  def self.make\n    T\n  end\nend"               => 0,
    "class Box(T)\nend\n\ndef Box.make\n  T\nend"                    => 0,
    "class Box(T)\nend\n\ndef Box.make\n  U\nend"                    => 1,
  }.each do |source, count|
    it "finds #{count} in #{source.inspect} (crystal build)" do
      undefined_constants(prelude + source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Paths, "a name looked up before a nearer module exists" do
  held = "module Clear\n  alias Any = PG::Numeric\n  class Held < Box(Any)\n  end\nend\n\n"
  nearer = "module Clear\n  module PG\n  end\nend\n"

  {
    "module PG\n  class Numeric\n  end\nend\n\n" => 0,
    "module PG\nend\n\n"                         => 1,
    ""                                           => 1,
  }.each do |outer, count|
    it "finds #{count} with #{outer.inspect} outside (crystal build)" do
      source = "class Object\nend\n\nclass Reference < Object\nend\n\nclass Box(T)\nend\n\n"
      undefined_constants(source + outer + held + nearer).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Paths, "an abstract method" do
  {
    "abstract def one(value : Missing) : Object"       => 0,
    "abstract def one(value : Object) : Missing"       => 1,
    "def one(value : Missing) : Object\n    self\nend" => 1,
  }.each do |definition, count|
    it "finds #{count} in #{definition.inspect} (crystal build)" do
      source = "class Object\nend\n\nclass Reference < Object\nend\n\n"
      source += "abstract class Shape\n  #{definition}\nend"
      undefined_constants(source).size.should eq(count)
    end
  end
end
