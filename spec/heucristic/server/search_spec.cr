require "../../spec_helper"

private def sites(path : String, source : String) : Heucristic::Index::Sites
  tree = Heucristic::Syntax.parse(source, path)
  raise "does not parse" if tree.is_a?(Heucristic::Syntax::Broken)

  Heucristic::Index::Sites.of(path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL)
end

private MACRO = "macro make\n  {{ Cup }}\nend"

describe Heucristic::Server::Search do
  it "looks for a name once in the project and only in the file asked for" do
    workspace = Heucristic::Index::Workspace.new
    workspace.update_sites(sites("plain.cr", "Cup"))
    workspace.update_sites(sites("macro.cr", MACRO))
    workspace.update_sites(sites("other.cr", "macro make\n  {{ Mug }}\nend"))
    search = Heucristic::Server::Search.new(workspace)
    everywhere = Heucristic::Server::Everywhere.new

    search.mentioning("Cup", everywhere).map(&.path).should eq(["plain.cr", "macro.cr"])
    search.mentioning("Cup", everywhere).should be(search.mentioning("Cup", everywhere))
    search.with_macros("Cup", everywhere).map(&.path).should eq(["macro.cr"])
    search.with_macros("Cup", everywhere).should be(search.with_macros("Cup", everywhere))

    plain = Heucristic::Server::InFile.new("plain.cr")
    search.mentioning("Cup", plain).map(&.path).should eq(["plain.cr"])
    search.with_macros("Cup", plain).should be_empty
    search.mentioning("Mug", plain).should be_empty
    search.mentioning("Cup", Heucristic::Server::InFile.new("gone.cr")).should be_empty
  end

  it "reads the macro code of a file once for each name" do
    workspace = Heucristic::Index::Workspace.new
    first = sites("a.cr", MACRO)
    second = sites("b.cr", "#{MACRO}\nmacro fill\n  {{ Cup }} {{ Mug }}\nend")
    search = Heucristic::Server::Search.new(workspace)

    search.macro_paths(first, "Cup").size.should eq(1)
    search.macro_paths(first, "Cup").should be(search.macro_paths(first, "Cup"))
    search.macro_paths(second, "Cup").size.should eq(2)
    search.macro_paths(second, "Mug").size.should eq(1)
  end

  it "unfolds a file once for each name" do
    source = "{% if flag?(:a) %}\n  cup = 1\n{% end %}\n{% if flag?(:b) %}\n  mug = 1\n{% end %}\n"
    file = sites("a.cr", source)
    search = Heucristic::Server::Search.new(Heucristic::Index::Workspace.new)

    search.unfolded(file, "cup").tree.should be(search.unfolded(file, "cup").tree)
    search.unfolded(file, "cup").tree.should_not be(search.unfolded(file, "mug").tree)
  end
end
