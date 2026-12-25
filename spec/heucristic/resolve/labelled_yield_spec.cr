require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  struct NamedTuple
    def each(&) : Nil
      {% for key in T %}
        yield {{key.symbolize}}, self[{{key.symbolize}}]
      {% end %}
    end

    def each_key(&) : Nil
      {% for key in T %}
        yield {{key.symbolize}}
      {% end %}
    end

    def each_value(&) : Nil
      {% for key in T %}
        yield self[{{key.symbolize}}]
      {% end %}
    end

    def map(&)
      {% for key in T %}
        yield {{key.symbolize}}, self[{{key.symbolize}}]
      {% end %}
    end

    def to_a(&)
      {% for key in T %}
        yield({ {{key.symbolize}}, self[{{key.symbolize}}] })
      {% end %}
    end

    def sift(&)
      {% for key in T %}
        yield self
      {% end %}
    end
  end

  struct NamedTuple
    def self.map(&)
      {% for key in T %}
        yield 1
      {% end %}
    end
  end

  class Shelf
    def map(&)
      {% for var in @type.instance_vars %}
        yield 1
      {% end %}
    end
  end

  n = {a: 1, b: "x"}
  one = {a: 1}
  CR

describe Heucristic::Resolve::BlockInputs, "with a NamedTuple" do
  {
    "n.each { |k, v| k.size }"    => "Symbol",
    "n.each { |k, v| v.size }"    => "Int32 | String",
    "one.each { |k, v| v.size }"  => "Int32",
    "n.each { |k| k.size }"       => "Symbol",
    "n.each_key { |k| k.size }"   => "Symbol",
    "n.each_value { |v| v.size }" => "Int32 | String",
    "n.map { |k, v| k.size }"     => "Symbol",
    "n.map { |k, v| v.size }"     => "Int32 | String",
    "n.to_a { |k, v| v.size }"    => "Int32 | String",
  }.each do |body, type|
    it "types `#{body}` as #{type} (crystal run)" do
      top_level_receivers(PRELUDE, body).should eq([type])
    end
  end

  it "yields one pair for to_a (crystal run: Tuple(Symbol, Int32 | String))" do
    source = "#{PRELUDE}\nn.to_a { |pair| pair.size }"
    receiver_of_size(source, "pair.size").should eq("Tuple(Symbol, Int32 | String)")
  end

  it "knows the keys but not the values of a NamedTuple whose keys are not stated" do
    body = "def pick(**opts)\n  opts.each { |k, v| k.size; v.size }\nend"
    key, value = top_level_receivers(PRELUDE, body)
    key.should eq("Symbol")
    value.should start_with("unknown (")
  end

  {
    "n.each_key { |k, v| v.size }",
    "n.sift { |v| v.size }",
    "NamedTuple.map { |k| k.size }",
    "Shelf.new.map { |k| k.size }",
  }.each do |body|
    it "gives no type in `#{body}`" do
      top_level_receivers(PRELUDE, body).first.should start_with("unknown (")
    end
  end
end
