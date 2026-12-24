require "../../spec_helper"

private UNIONS = {
  {"{1, 'c'}", "{1, nil}", "Tuple(Int32, Char | Nil)"},
  {"{1}", "{1}", "Tuple(Int32)"},
  {"{1}", "{1, 'c'}", "Tuple(Int32) | Tuple(Int32, Char)"},
  {"{ {1} }", "{ {'c'} }", "Tuple(Tuple(Int32 | Char))"},
  {"{a: 1, b: 'c'}", "{b: nil, a: 1}", "NamedTuple(a: Int32, b: Char | Nil)"},
  {"{a: 1}", "{b: 'c'}", "NamedTuple(a: Int32) | NamedTuple(b: Char)"},
  {"{1}", "{a: 1}", "Tuple(Int32) | NamedTuple(a: Int32)"},
  {"{1}", "nil", "Tuple(Int32) | Nil"},
}

private WRITTEN = {
  {"Tuple(Int32) | Tuple(Char)", "Tuple(Int32 | Char)"},
  {"NamedTuple(k: Int32) | Nil | NamedTuple(k: Char)", "NamedTuple(k: Int32 | Char) | Nil"},
}

private KEYS = {
  {"value[:a]", "Int32"},
  {"value[\"a\"]", "Int32"},
  {"value[\"b\"]?", "String"},
  {"value[:c]?", "Nil"},
  {"value[\"c\"]?", "Nil"},
  {"value[key]", "Int32 | String"},
  {"value[key]?", "Int32 | String | Nil"},
  {"value[\"\#{key}\"]", "Int32 | String"},
}

private def read_by_key(call : String) : String
  source = <<-CR
    struct NamedTuple
      def [](key : Symbol | String)
      end

      def []?(key : Symbol | String)
      end
    end

    KEY = :a

    def go(value : NamedTuple(a: Int32, b: String), key : String) : Nil
      #{call}.size
    end
    CR
  receiver_of_size(source, "#{call}.size")
end

describe Heucristic::Resolve::Receiver, "a named tuple read by key" do
  KEYS.each do |(call, type)|
    it "types #{call} (crystal run): #{type}" do
      read_by_key(call).should eq(type)
    end
  end

  it "leaves a constant key unknown, because its value decides the type" do
    read_by_key("value[KEY]").should start_with("unknown (")
  end
end

describe Heucristic::Resolve::UnionRef do
  UNIONS.each do |(left, right, type)|
    it "types #{left} or #{right} as the compiler does: #{type}" do
      source = "def go(flag : Bool) : Nil\n  value = flag ? #{left} : #{right}\n  value.size\nend"
      receiver_of_size(source, "value.size").should eq(type)
    end
  end

  WRITTEN.each do |(written, type)|
    it "reads #{written} as the compiler does: #{type}" do
      source = "def go(value : #{written}) : Nil\n  value.size\nend"
      receiver_of_size(source, "value.size").should eq(type)
    end
  end
end
