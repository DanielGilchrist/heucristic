require "../../spec_helper"

private alias MacroUses = Heucristic::Check::MacroUses

private def unsettled?(source : String, library : String = "") : Bool
  workspace = Heucristic::Index::Workspace.new
  index(workspace, "/project/library.cr", library)
  text, tree = index(workspace, "/project/a.cr", source)
  sites = Heucristic::Index::Sites.of("/project/a.cr", text, tree, SPEC_CRYSTAL)
  MacroUses.any?(sites, workspace)
end

private def index(
  workspace : Heucristic::Index::Workspace,
  path : String,
  source : String,
) : {Heucristic::Document::Text, Crystal::ASTNode}
  text = Heucristic::Document::Text.new(source)
  tree = Heucristic::Syntax.parse(source, path)
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace.update(Heucristic::Index::Collector.collect(path, text, tree, SPEC_CRYSTAL))
  {text, tree}
end

describe Heucristic::Check::MacroUses do
  it "ignores a macro that declares nothing, and its calls" do
    unsettled?("macro show(drink)\n  puts {{drink}}.size\nend\nshow(tea)").should be_false
  end

  it "ignores macro code in a method body, which cannot declare a method" do
    unsettled?("def go\n  {% if flag?(:a) %}\n    1\n  {% end %}\n  {{1 + 1}}\nend").should be_false
  end

  it "counts macro code in a method that may set a local the rest of the method reads" do
    unsettled?("def go\n  {% begin %}\n    a = 1\n  {% end %}\n  a\nend").should be_true
    unsettled?("def go\n  {% begin %}\n    a == 1\n  {% end %}\nend").should be_false
    unsettled?("def go\n  {% a = 1 %}\n  {{a}}\nend").should be_false
  end

  it "counts a declaring macro called on the type that holds it, not a method of that name" do
    library = "class Template\n  macro setup(type)\n    class {{type}}\n    end\n  end\nend"
    unsettled?("Template.setup(Made)", library).should be_true
    unsettled?("Other.setup(Made)", library).should be_false
  end

  it "counts macro code after a method" do
    unsettled?("def go\nend\n{{1}}").should be_true
  end

  it "counts macro code at the top level and in a type body" do
    unsettled?("{% if flag?(:a) %}\n  1\n{% end %}").should be_true
    unsettled?("{% for name in [1] %}\n  1\n{% end %}").should be_true
    unsettled?("class A\n  {{FIELDS}}\nend").should be_true
  end

  it "counts a macro that declares, whose generated methods are stale until a save" do
    unsettled?("macro add(name)\n  def {{name}}\n  end\nend").should be_true
  end

  it "counts a macro that calls one that declares" do
    library = "macro add(name)\n  def {{name}}\n  end\nend"
    unsettled?("macro both(name)\n  add {{name}}\nend", library).should be_true
    unsettled?("macro both(name)\n  other {{name}}\nend", library).should be_false
  end

  it "counts a call to a macro that declares" do
    library = "macro add(name)\n  def {{name}}\n  end\nend"
    unsettled?("add foo", library).should be_true
    unsettled?("other foo", library).should be_false
  end
end
