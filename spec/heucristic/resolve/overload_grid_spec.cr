require "../../spec_helper"
require "../../support/size_receivers"

private record Grid, call : String, rows : Array(Tuple(String, String))

private GRIDS = {
  Grid.new(%(f("a")), [
    {"a : String", "2111112111111111111"},
    {"a : Object", "2211212111111112111"},
    {"a", "2222222211111112112"},
    {"a : _", "2212222111111112111"},
    {"a : String | Int32", "2111212111111111111"},
    {"a : T", "2211222111111112111"},
    {"a : String, b = 1", "2111112111111111111"},
    {"a, b = 1", "2222222211111112112"},
    {"a : String, *r", "2222222221111112112"},
    {"a, *r", "2222222222111112112"},
    {"*r", "2222222222221222112"},
    {"*r : String", "2222222222121222112"},
    {"a : String, *r : Int32", "222222222222-222222"},
    {"a : String, *, k = 1", "2222222211111212112"},
    {"a, *, k = 1", "2222222211111222112"},
    {"a : Object, k = 1", "2211212111111112111"},
    {"a : Object, **o", "2222222222221222212"},
    {"*r, **o", "2222222222221222222"},
    {"a = 1", "2222222211111112112"},
  ]),
  Grid.new(%(f("a", k: 1)), [
    {"a : String, *, k", "21111211121"},
    {"a : Object, *, k : Int32", "12111211111"},
    {"a, *, k : Object", "12211211121"},
    {"a : String, *, k = 1", "11121211111"},
    {"a : Object, *, k = 1", "11122211111"},
    {"a : Object, k = 1", "11111211111"},
    {"a : String, **o", "22222221122"},
    {"a, **o", "22222222122"},
    {"*r, **o", "22222222222"},
    {"a : String, *, k : Int32 | String", "11111211121"},
    {"a : String, **o : Int32", "22222211122"},
  ]),
  Grid.new(%(f(Pair(Int32, String).new)), [
    {"x : Pair(Int32, String)", "21111"},
    {"x : Pair(Int32, Object)", "22111"},
    {"x : Pair(Object, String)", "21211"},
    {"x : Pair", "22221"},
    {"x : Object", "22222"},
  ]),
  Grid.new(%(f("a", b: 1)), [
    {"a, b, **o", "212112"},
    {"a, *, b", "222112"},
    {"a, b", "112112"},
    {"a, **o", "222222"},
    {"a, *, b = 1", "212122"},
    {"a : String, b : Int32", "111112"},
  ]),
  Grid.new(%(f("a", 1, k: 1)), [
    {"a, *r : Int32, k", "11112222"},
    {"a, *r : Object, k", "11112222"},
    {"a, *r, k", "22222222"},
    {"a : String, *r : Int32, k", "11112121"},
    {"a : String, b : Int32, k : Int32", "11112111"},
    {"a, b = 1, *r, k", "11112222"},
    {"a : String, b = 1, *r, k", "11112121"},
    {"a : Object, b = 1, *r, k", "11112122"},
  ]),
  Grid.new(%(f("a", k: 1, j: 1)), [
    {"a, *, k, j", "221112"},
    {"a, *, j, k", "221112"},
    {"a, *, k, **o", "222122"},
    {"a, *, j, **o", "221222"},
    {"a, **o", "221122"},
    {"a, *, k : Int32, j", "111112"},
  ]),
}

private def winner(first : String, second : String, call : String) : Char
  prelude = <<-CR
    class Object
    end
    class Reference < Object
    end
    class String < Reference
    end
    struct Int32
    end
    class Pair(K, V) < Reference
    end
    def f(#{first}) : Int32#{free(first)}
    end
    def f(#{second}) : Char#{free(second)}
    end
    CR
  case size_receivers(prelude, "d = #{call}; d.size")
  when ["Int32"] then '1'
  when ["Char"]  then '2'
  else                '-'
  end
end

private def free(parameters : String) : String
  parameters.ends_with?(": T") ? " forall T" : ""
end

describe Heucristic::Resolve::OverloadOrder do
  GRIDS.each do |grid|
    grid.rows.each do |first, winners|
      it "picks the def the compiler does for #{grid.call} after (#{first})" do
        grid.rows.join { |second, _| winner(first, second, grid.call) }.should eq(winners)
      end
    end
  end
end

private def collected(
  path : String,
  source : String,
  & : Heucristic::Index::File ->
) : Array(Heucristic::Index::Def)
  tree = Heucristic::Syntax.parse(source, path)
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  text = Heucristic::Document::Text.new(source)
  index = Heucristic::Index::Collector.collect(path, text, tree, SPEC_CRYSTAL)
  yield index
  index.defs
end

private record Ordered,
  order : Heucristic::Resolve::OverloadOrder,
  defs : Array(Heucristic::Index::Def)

private def order_of(files : Hash(String, String)) : Ordered
  workspace = Heucristic::Index::Workspace.new
  defs = files.flat_map do |path, source|
    collected(path, source) { |index| workspace.update(index) }
  end
  types = Heucristic::Resolve::Types.new(workspace)
  Ordered.new(Heucristic::Resolve::OverloadOrder.new(types), defs)
end

describe Heucristic::Resolve::OverloadOrder, "what it leaves undecided" do
  it "does not sort defs of two files, whose order nothing states" do
    found = order_of({"a.cr" => "def f(a)\nend\n", "b.cr" => "\ndef f(b : _)\nend\n"})
    found.order.sorted(found.defs).should be_nil
    found.order.before?(found.defs[1], found.defs[0]).should be_true
  end

  it "does not sort defs written at one place" do
    found = order_of({"a.cr" => "def f(a)\nend\ndef f(b : _)\nend\n"})
    first, second = found.defs
    found.order.sorted([first, second]).try(&.size).should eq(2)
    found.order.sorted([first, second.copy_with(name_span: first.name_span)]).should be_nil
  end

  {
    {"a def of another file", {"a.cr" => "def f(a)\nend\n", "b.cr" => "\ndef f(b)\nend\n"}},
    {"a def of another type", {
      "a.cr" => "class A\n  def f\n  end\nend\nclass B\n  def f\n  end\nend\n",
    }},
    {"a class method", {"a.cr" => "class A\n  def self.f\n  end\n  def f\n  end\nend\n"}},
    {"a def of another name", {"a.cr" => "def f\nend\ndef g\nend\n"}},
  }.each do |label, files|
    it "never says one replaces #{label}" do
      found = order_of(files)
      found.order.replaces?(found.defs[1], found.defs[0]).should be_false
    end
  end

  it "reads a changed alias once it is told of the edit" do
    workspace = Heucristic::Index::Workspace.new
    declared = "class A\nend\nclass B < A\nend\nalias C = B\n"
    collected("b.cr", declared) { |index| workspace.update(index) }
    source = "def f(x : A)\nend\ndef f(x : C)\nend\n"
    defs = collected("a.cr", source) { |index| workspace.update(index) }
    types = Heucristic::Resolve::Types.new(workspace)
    order = Heucristic::Resolve::OverloadOrder.new(types)
    order.before?(defs[1], defs[0]).should be_true

    changed = "class A\nend\nclass B < A\nend\nclass D\nend\nalias C = D\n"
    collected("b.cr", changed) { |index| workspace.update(index) }
    types.invalidate
    order.invalidate
    order.before?(defs[1], defs[0]).should be_false
  end
end
