require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  def flag : Bool
  end

  class Array(T)
    def each(& : T ->) : Nil
    end

    def map(& : T -> U) : Array(U) forall U
    end
  end

  CR

private def typed(literal : String) : String
  source = "outer = 1\nfound = #{literal}"
  top_level_receivers(PRELUDE, "#{source}\nfound.size").first
end

describe Heucristic::Resolve::Receiver, "a proc literal" do
  {
    "->{ 1 }"                                                  => "Proc(Int32)",
    "->{ }"                                                    => "Proc(Nil)",
    "->(x : Int32, y : Char) { y }"                            => "Proc(Int32, Char, Char)",
    "->(x : Int32) : Array(Int32) { [x] }"                     => "Proc(Int32, Array(Int32))",
    "->(x : Int32) { return 'c' if flag; x }"                  => "Proc(Int32, Int32 | Char)",
    "->(x : Int32) { return if flag; x }"                      => "Proc(Int32, Int32 | Nil)",
    "->(x : Int32) { return x }"                               => "Proc(Int32, Int32)",
    "->(x : Int32) { [1].each { |e| return 'c' if flag }; x }" => "Proc(Int32, Int32 | Char)",
    "->(x : Int32) { ['c'].each { |e| return e if flag }; x }" => "Proc(Int32, Int32 | Char)",
    "->(x : Int32) { ->{ return 'c' }; x }"                    => "Proc(Int32, Int32)",
    "->(x : Int32) { b = x; b = 'c' if flag; b }"              => "Proc(Int32, Char | Int32)",
    "->(x : Int32?) { return 'c' unless x; x }"                => "Proc(Int32 | Nil, Int32 | Char)",
    "->{ outer }"                                              => "Proc(Int32)",
    "->{ ->{ 1 } }"                                            => "Proc(Proc(Int32))",
    "[1].map { |m| ->{ m } }"                                  => "Array(Proc(Int32))",
    "[1].map { |m| ->(m : String) { m } }"                     => "Array(Proc(String, String))",
    "[1].map { |m| ->(m : Char) { return m if flag; m } }"     => "Array(Proc(Char, Char))",
  }.each do |literal, type|
    it "types `#{literal}` as #{type} (crystal run)" do
      typed(literal).should eq(type)
    end
  end

  it "reads its own parameter over one of the same name in the block around it" do
    body = "[1].each do |m|\n  found = ->(m : Char) { m }\n  found.size\nend"
    top_level_receivers(PRELUDE, body).should eq(["Proc(Char, Char)"])
  end

  [
    "->(x : Int32) : StaticArray(Int32, sizeof(Int32)) { x }",
    "->{ missing }",
    "->(x : Int32) { return missing if flag; x }",
    "->(x : Missing) { 1 }",
  ].each do |literal|
    it "gives `#{literal}` no type" do
      typed(literal).should start_with("unknown (")
    end
  end
end
