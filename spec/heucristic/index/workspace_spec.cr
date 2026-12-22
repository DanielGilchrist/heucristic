require "../../spec_helper"

private def file(path : String, source : String) : Heucristic::Index::File
  tree = Heucristic::Syntax.parse(source, path)
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  Heucristic::Index::Collector.collect(
    path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
  )
end

describe Heucristic::Index::Workspace do
  it "merges reopenings from several files and forgets a removed file" do
    workspace = Heucristic::Index::Workspace.new
    workspace.update(file("a.cr", "class Foo\n  include Bar\n  @x : Int32\nend\n"))
    workspace.update(file("b.cr", "class Foo\n  def go; end\nend\nalias Names = Array(String)\n"))

    workspace.namespaces(public_type("Foo")).map(&.path).should eq(["a.cr", "b.cr"])
    workspace.mixins_of(public_type("Foo")).size.should eq(1)
    workspace.instance_vars_of(public_type("Foo")).map(&.name).should eq(["@x"])
    workspace.named("go").size.should eq(1)
    workspace.aliases(public_type("Names")).size.should eq(1)

    workspace.remove("a.cr")
    workspace.namespaces(public_type("Foo")).map(&.path).should eq(["b.cr"])
    workspace.mixins_of(public_type("Foo")).should be_empty
    workspace.instance_vars_of(public_type("Foo")).should be_empty
  end

  it "replaces a file's entries on update" do
    workspace = Heucristic::Index::Workspace.new
    workspace.update(file("a.cr", "class Foo; end\n"))
    workspace.update(file("a.cr", "class Bar; end\n"))

    workspace.namespaces(public_type("Foo")).should be_empty
    workspace.namespaces(public_type("Bar")).size.should eq(1)
  end

  {% for owners in [3, 20] %}
    it "finds the defs of one owner among {{ owners }} that share a name, as files come and go" do
      workspace = Heucristic::Index::Workspace.new
      {{ owners }}.times do |index|
        source = "class C#{index}\n  def go(a); end\n  def go; end\nend\n"
        workspace.update(file("#{index}.cr", source))
      end
      workspace.update(file("more.cr", "class C1\n  def go(a, b); end\nend\n"))
      sizes = -> do
        found = Array(Int32).new
        workspace.each_named("go", public_type("C1")) { |entry| found << entry.parameters.size }
        found
      end

      sizes.call.should eq([1, 0, 2])
      workspace.update(file("late.cr", "class C1\n  def go(a, b, c, d); end\nend\n"))
      sizes.call.should eq([1, 0, 2, 4])
      workspace.remove("late.cr")
      workspace.defines?(public_type("C1"), "go").should be_true
      workspace.defines?(public_type("C1"), "stop").should be_false
      workspace.defines?(public_type("Missing"), "go").should be_false

      workspace.update(file("more.cr", "class C1\n  def go(a, b, c); end\nend\n"))
      sizes.call.should eq([1, 0, 3])
      workspace.remove("1.cr")
      sizes.call.should eq([3])
      workspace.remove("more.cr")
      sizes.call.should be_empty
      workspace.defines?(public_type("C1"), "go").should be_false
    end
  {% end %}
end
