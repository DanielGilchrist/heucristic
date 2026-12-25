require "../../spec_helper"
require "../../../tools/score/types/comparison"
require "../../../tools/score/types/compiled_type"

private VERDICTS = {
  {"Int32", "Int32", "Same"},
  {"Int32 | String", "(String | Int32)", "Same"},
  {"Array(Int32 | String)", "Array(String | Int32)", "Same"},
  {"Leaf", "Leaf+", "Same"},
  {"Void", "Nil", "Same"},
  {"NamedTuple(a: Int32)", "NamedTuple(a: Int32)", "Same"},
  {"Array(Nested)", "Array(Int32 | Array(Nested))", "Same"},
  {"Int32 | Nil", "Int32", "Wider"},
  {"Base", "Leaf", "Wider"},
  {"Base.class", "Leaf.class", "Wider"},
  {"(Int32 | Nil).class", "(Nil | Int32).class", "Same"},
  {"(Int32 | Nil).class", "Int32.class", "Wider"},
  {"Int32", "NoReturn", "Wider"},
  {"Leaf | Other", "Base+", "Merged"},
  {"Int32", "(Int32 | Nil)", "Wrong"},
  {"Int32", "String", "Wrong"},
  {"Leaf.class", "Other.class", "Wrong"},
  {"Leaf", "Leaf.class", "Wrong"},
  {"Array(Int32)", "Array(String)", "Wrong"},
  {"Tuple(Int32)", "Tuple(Int32, Int32)", "Wrong"},
  {"NamedTuple(a: Int32)", "NamedTuple(b: Int32)", "Wrong"},
}

private SOURCE = <<-CR
  class Base
  end

  class Leaf < Base
  end

  class Other < Base
  end

  alias Nested = Int32 | Array(Nested)
  CR

private def types_over(source : String) : Heucristic::Resolve::Types
  tree = Heucristic::Syntax.parse(source, "a.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  workspace.update(
    Heucristic::Index::Collector.collect(
      "a.cr", Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
    )
  )
  Heucristic::Resolve::Types.new(workspace)
end

private def read(text : String) : Heucristic::Resolve::Resolved
  type = Score::Types::CompiledType.new(types_over(SOURCE)).read(text, ["T"])
  raise "cannot read #{text}" if type.is_a?(Score::Types::Unreadable)

  type
end

describe Score::Types::Comparison do
  comparison = Score::Types::Comparison.new(types_over(SOURCE))

  VERDICTS.each do |(ours, theirs, verdict)|
    it "calls #{ours} against the compiler's #{theirs} #{verdict.downcase}" do
      comparison.verdict(read(ours), read(theirs)).to_s.should eq(verdict)
    end
  end

  it "accepts any compiled type for a type variable" do
    comparison.verdict(read("T"), read("Int32")).should_not eq(
      Score::Types::Comparison::Verdict::Wrong
    )
  end

  it "knows a type with an unknown part is incomplete" do
    unknown = Heucristic::Resolve::Unknown.new(:no_annotation, "nothing")
    partial = Heucristic::Resolve::TypeRef.of(:array, [unknown] of Heucristic::Resolve::Resolution)
    comparison.complete?(partial).should be_false
    comparison.complete?(read("Array(Int32)")).should be_true
  end
end
