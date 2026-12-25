require "../../spec_helper"
require "../../support/receivers"

private def expanded(expansion : String) : String
  source = "macro made(name)\nend\n\nvalue = made(1)\nvalue.size"
  receiver_of_size(source, "value.size", [expansion_at(source, "made(1)", "made", expansion)])
end

describe Heucristic::Resolve::MacroExpansions, "with locals assigned in a straight line" do
  {
    "a = uninitialized Int32\na"                                  => "Int32",
    "a = uninitialized ::Array(typeof(1, 'c'))\na.size\na"        => "Array(Int32 | Char)",
    "a = 1\na = 'c'\na"                                           => "Char",
    "a = 1\nb = a\na = 'c'\nb"                                    => "Int32",
    "a = 'c'\nb = uninitialized typeof(a)\nb"                     => "Char",
    "a = 'c'\nb = uninitialized ::Array(typeof(a))\nb"            => "Array(Char)",
    "a = 'c'\nb = [] of typeof(a)\nb"                             => "Array(Char)",
    "a = Int32\na"                                                => "Int32.class",
    "a = 1\nb = [] of typeof(a)\na = 'c'\nc = [] of typeof(a)\nc" => "Array(Char)",
  }.each do |expansion, type|
    it "types `#{expansion}` as #{type} (crystal run)" do
      expanded(expansion).should eq(type)
    end
  end

  [
    "if rand > 2\n  a = uninitialized Int32\nend\na",
    "a = 1\nif rand > 2\n  a = 'c'\nend\na",
  ].each do |expansion|
    it "gives no type to `#{expansion}`, where a branch assigns the local" do
      expanded(expansion).should start_with("unknown (macro")
    end
  end
end
