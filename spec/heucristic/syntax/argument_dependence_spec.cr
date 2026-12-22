require "../../spec_helper"

private DEPENDS = {
  "T", "T?", "T | Nil", "T.class", "Array(T)", "T(Int32)", "{Int32, T}", "{name: T}", "T -> Nil",
  "Int32 -> T", "typeof(first)", "Array(typeof(first))",
}

private INDEPENDENT = {
  "Int32", "Array(Int32)", "self", "Array(self)?", "_", "::T", "T::Inner", "U", "{name: Int32}",
  "Int32 -> Nil", "StaticArray(Int32, 3)",
}

private def dependent?(source : String) : Bool
  tree = Heucristic::Syntax.parse("def f : #{source}; end", "a.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::Def)

  node = tree.return_type
  raise "missing return type" unless node
  type = Heucristic::Syntax::TypeReader.read(node)
  raise "unsupported #{source}" unless type.is_a?(Heucristic::Syntax::Type)

  Heucristic::Syntax::ArgumentDependence.within?(type, ["T"])
end

describe Heucristic::Syntax::ArgumentDependence do
  it "finds a free variable or a typeof anywhere in a type" do
    DEPENDS.reject { |source| dependent?(source) }.to_a.should be_empty
  end

  it "finds nothing in a type the arguments cannot change" do
    INDEPENDENT.select { |source| dependent?(source) }.to_a.should be_empty
  end
end
