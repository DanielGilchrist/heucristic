require "../../spec_helper"

private def sites(path : String, source : String) : Heucristic::Index::Sites
  tree = Heucristic::Syntax.parse(source, path)
  raise "does not parse" if tree.is_a?(Heucristic::Syntax::Broken)

  Heucristic::Index::Sites.of(path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL)
end

private def users(workspace : Heucristic::Index::Workspace) : Array(String)
  calls = {"go", "stop"}.to_a.map { |name| workspace.call_uses(name).join(" ", &.sites.path) }
  calls + {"Outer", "Inner"}.to_a.map { |name| workspace.path_uses(name).join(" ", &.sites.path) }
end

describe Heucristic::Index::Workspace do
  it "replaces every call and path of an edited file and keeps those of the others" do
    workspace = Heucristic::Index::Workspace.new
    workspace.update_sites(sites("a.cr", "go\ngo\nstop\nOuter::Inner\nOuter"))
    workspace.update_sites(sites("b.cr", "go\nOuter::Inner"))
    users(workspace).should eq(["a.cr a.cr b.cr", "a.cr", "a.cr a.cr b.cr", "a.cr b.cr"])

    workspace.update_sites(sites("a.cr", "go"))
    users(workspace).should eq(["b.cr a.cr", "", "b.cr", "b.cr"])
    workspace.remove_sites("b.cr")
    users(workspace).should eq(["a.cr", "", "", ""])
  end
end
