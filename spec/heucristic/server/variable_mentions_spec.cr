require "../../spec_helper"

private def sites(path : String, source : String) : Heucristic::Index::Sites
  tree = Heucristic::Syntax.parse(source, path)
  raise "does not parse" if tree.is_a?(Heucristic::Syntax::Broken)

  Heucristic::Index::Sites.of(
    path, Heucristic::Document::Text.new(source), tree,
    Heucristic::CrystalVersion::Unknown.new("spec")
  )
end

private def everywhere : Heucristic::Server::Everywhere
  Heucristic::Server::Everywhere.new
end

describe Heucristic::Server::VariableMentions do
  it "searches a name once until a file changes" do
    workspace = Heucristic::Index::Workspace.new
    workspace.update_sites(sites("a.cr", "class A\n  @size = 1\nend"))
    mentions = Heucristic::Server::VariableMentions.new(workspace)
    first = mentions.of("@size", everywhere)
    first.size.should eq(1)
    mentions.of("@size", everywhere).should be(first)
    mentions.of("@other", everywhere).should be_empty

    workspace.update_sites(sites("b.cr", "class B\n  @size = 1\n  @size\nend"))
    mentions.of("@size", everywhere).size.should eq(3)
    workspace.remove_sites("a.cr")
    mentions.of("@size", everywhere).size.should eq(2)
    in_a = Heucristic::Server::InFile.new("a.cr")
    mentions.of("@size", in_a).should be_empty
  end

  it "keeps a handful of names" do
    workspace = Heucristic::Index::Workspace.new
    mentions = Heucristic::Server::VariableMentions.new(workspace)
    first = mentions.of("@a", everywhere)
    Heucristic::Server::VariableMentions::KEPT_NAMES.times do |index|
      mentions.of("@b#{index}", everywhere)
    end
    mentions.of("@a", everywhere).should_not be(first)
  end
end
