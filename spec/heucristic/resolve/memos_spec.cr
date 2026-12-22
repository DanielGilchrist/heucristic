require "../../spec_helper"

private UNKNOWN = Heucristic::Resolve::Unknown.new(:no_annotation, "memo")

describe Heucristic::Resolve::Memos do
  it "keeps the memos of the most recently focused files and drops the oldest" do
    memos = Heucristic::Resolve::Memos.new
    memos.focus("a.cr")
    memos.typed_values[1_u64] = Heucristic::Resolve::Receiver::TypedValue.new(
      Crystal::Nop.new, UNKNOWN
    )
    memos.focus("b.cr")
    memos.typed_values.should be_empty
    memos.focus("a.cr")
    memos.typed_values[1_u64]?.try(&.result).should eq(UNKNOWN)

    {"c.cr", "d.cr", "e.cr", "f.cr"}.each { |path| memos.focus(path) }
    memos.focus("a.cr")
    memos.typed_values.should be_empty
  end

  it "clears every file's node memos when any file changes" do
    memos = Heucristic::Resolve::Memos.new
    memos.focus("a.cr")
    memos.typed_values[1_u64] = Heucristic::Resolve::Receiver::TypedValue.new(
      Crystal::Nop.new, UNKNOWN
    )
    memos.focus("b.cr")
    memos.forget("b.cr")
    memos.focus("a.cr")
    memos.typed_values.should be_empty
  end
end
