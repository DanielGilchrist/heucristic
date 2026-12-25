require "../../spec_helper"

private SHIMS = <<-CR
  module Enumerable(T)
    def reduce(memo : U, & : U, T -> U) : U forall U
    end

    def flat_map(& : T -> Array(U) | Iterator(U) | U) : Array(U) forall U
    end
  end
  CR

private CALLS = {
  {"list.reduce(nil) { |memo, item| item }", "Nil | Int32"},
  {"list.reduce(nil) { |memo, item| memo ? 'c' : item }", "Nil | Char | Int32"},
  {"list.reduce('c') { |memo, item| 'd' }", "Char"},
  {"list.flat_map { |item| flag ? [1] : 'c' }", "Array(Int32 | Char)"},
  {"list.flat_map { |item| flag ? [1] : ['c'] }", "Array(Int32 | Char)"},
  {"list.flat_map { |item| flag ? [1] : [nil] }", "Array(Int32 | Nil)"},
  {"list.flat_map { |item| flag ? 1 : 'c' }", "Array(Int32 | Char)"},
}

private MEMOS = {
  {"list.reduce(0) { |memo, item| memo.size; item }", "Int32"},
  {"list.reduce(nil) { |memo, item| memo.size; item }", "Nil | Int32"},
  {"list.reduce(nil) { |memo, item| memo.size; memo ? 'c' : item }", "Nil | Char | Int32"},
  {"list.reduce(memo: nil) { |memo, item| memo.size; item }", "Nil | Int32"},
  {"list.reduce(0) { |memo, item| list.reduce(memo) { |a, b| memo.size; b } }", "Int32"},
  {"list.reduce(nil) { |a, b| list.reduce(a) { |memo| memo.size; 'c' }; b }", "Nil | Int32 | Char"},
}

private def result_of(call : String) : String
  type_before("size", call + ".size")
end

private def memo_of(call : String) : String
  type_before("memo.size", call)
end

private def type_before(marker : String, call : String) : String
  source = <<-CR
    module Enumerable(T)
      def reduce(memo, &)
      end

      def flat_map(&)
      end
    end

    module Iterator(T)
    end

    class Array(T)
      include Enumerable(T)
    end

    class Run
      def go(list : Array(Int32), flag : Bool) : Nil
        #{call}
      end
    end
    CR
  line = source.lines.index!(&.includes?(call))
  column = source.lines[line].rindex!(marker) + marker.size - "size".size
  expansions = Array(Heucristic::Index::MacroExpansion).new
  receiver_at(source, line + 1, column + 1, expansions, shims_from(SHIMS))
end

describe Heucristic::Resolve::Receiver, "free variables a block fixes" do
  CALLS.each do |(call, type)|
    it "types #{call} as the compiler does: #{type}" do
      result_of(call).should eq(type)
    end
  end

  MEMOS.each do |(call, type)|
    it "types memo in #{call} as the compiler does: #{type}" do
      memo_of(call).should eq(type)
    end
  end

  it "does not keep the memo's type when the block's result is unknown" do
    result_of("list.reduce('c') { |memo, item| missing(item) }").should contain("unknown")
  end

  it "gives up on a memo that grows forever" do
    result_of("list.reduce(1) { |memo, item| [memo] }").should contain("unknown")
  end

  it "is unknown inside the block when the block's result is" do
    memo_of("list.reduce('c') { |memo, item| memo.size; missing(item) }").should contain("unknown")
  end
end
