require "../../spec_helper"

private SOURCE = <<-CR
  class A
    def go : Nil; end
  end
  class B < A; end
  class Apart
    def go : Nil; end
  end
  module M
    def self.make : Nil; end
  end
  module Lent
    def lend : Nil; end
  end
  include Lent
  CR

private def type(name : String) : Heucristic::Resolve::TypeRef
  Heucristic::Resolve::TypeRef.new(
    Heucristic::Index::Public.new(name), Array(Heucristic::Resolve::Resolution).new
  )
end

describe Heucristic::Resolve::OwnedBy do
  it "rules out a class that is not related to the method's owner" do
    tree = Heucristic::Syntax.parse(SOURCE, "a.cr")
    raise "does not parse" if tree.is_a?(Heucristic::Syntax::Broken)

    workspace = Heucristic::Index::Workspace.new
    text = Heucristic::Document::Text.new(SOURCE)
    workspace.update(Heucristic::Index::Collector.collect("a.cr", text, tree, SPEC_CRYSTAL))
    types = Heucristic::Resolve::Types.new(workspace)
    methods = Heucristic::Resolve::Methods.new(workspace, types)
    owner = Heucristic::Index::Public.new("A")
    owned = Heucristic::Resolve::OwnedBy.new(methods, workspace, workspace.defs_of(owner))

    written = Crystal::Call.new(Crystal::Var.new("x"), "go")
    {"A", "B", "Apart"}.map { |name| owned.reachable?(written, type(name)) }
      .should eq({true, true, false})
    {"A", "B", "Apart"}.map do |name|
      owned.reachable?(written, Heucristic::Resolve::MetaRef.new(type(name)))
    end.should eq({true, true, false})
    owned.reachable?(Crystal::Call.new(nil, "go"), type("Apart")).should be_false

    made = workspace.defs_of(Heucristic::Index::Public.new("M"))
    owned = Heucristic::Resolve::OwnedBy.new(methods, workspace, made)
    {"M", "Apart"}.map do |name|
      owned.reachable?(written, Heucristic::Resolve::MetaRef.new(type(name)))
    end.should eq({true, false})

    lent = workspace.defs_of(Heucristic::Index::Public.new("Lent"))
    owned = Heucristic::Resolve::OwnedBy.new(methods, workspace, lent)
    owned.reachable?(Crystal::Call.new(nil, "lend"), type("Apart")).should be_true
    owned.reachable?(written, type("Apart")).should be_false
  end
end
