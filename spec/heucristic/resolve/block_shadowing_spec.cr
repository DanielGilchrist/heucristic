require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Array(T)
    def map(& : T -> U) : Array(U) forall U
    end

    def first : T
    end
  end
  CR

describe Heucristic::Resolve::Receiver, "a block parameter named like an outer variable" do
  [
    SizedAs.new(%(d = "s"; e = [1].map { |d| d }; e.size; d.size), ["Array(Int32)", "String"]),
    SizedAs.new(%(d = "s"; e = [1].map { |d| d = 'c'; d }; e.size), ["Array(Char)"]),
    SizedAs.new(%(d = "s"; e = [{1, 'c'}].map { |(d, f)| d }; e.size), ["Array(Int32)"]),
    SizedAs.new(
      %(d = "s"; e = [{1, {2.5, 1}}].map { |(f, (d, g))| d }; e.size),
      ["Array(Float64)"]
    ),
    SizedAs.new(%(d = "s"; e = [1].map { |f| d }; e.size), ["Array(String)"]),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end
