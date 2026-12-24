require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  struct Int32
  end

  class String
  end

  class Other
  end

  def each(&) : Nil
    yield
  end

  def pair : {String, Int32}
  end
  CR

describe Heucristic::Resolve::Receiver, "locals of a macro branch" do
  [
    SizedAs.new(
      "each do a = Other.new; end; {% if true %} each do a = 1; a.size; end; {% end %}",
      ["Int32"]
    ),
    SizedAs.new("{% if true %} a = 1; a.size; {% end %}", ["Int32"]),
    SizedAs.new("a = 1; {% if true %} a.size; a = \"s\"; a.size; {% end %}", ["Int32", "String"]),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end

describe Heucristic::Resolve::Receiver, "a tuple assigned in a begin; and its rescue" do
  [
    SizedAs.new(
      "begin; a, b = pair; rescue; a, b = pair; end; a.size; b.size", ["String", "Int32"]
    ),
    SizedAs.new(
      "begin; a, b = pair; rescue; a = \"s\"; end; a.size; b.size", ["String", "Int32 | Nil"]
    ),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end
