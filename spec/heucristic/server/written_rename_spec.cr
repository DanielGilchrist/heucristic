require "../../spec_helper"
require "../../support/renamed"

private KIND = "enum Kind\n  HTTPError\n  Red\nend\n\ndef f(kind : Kind) : Nil\nend\n\n"

describe Heucristic::Server::Loop, "rename of what is written" do
  {
    {KIND + "f(:HTTPError)\nf(Kind::HTTP‸Error)", "Timeout", "f(:timeout)\nf(Kind::Timeout)"},
    {KIND + "f(:http_error)\nf(Kind::HTTP‸Error)", "Timeout", "f(:timeout)\nf(Kind::Timeout)"},
    {KIND + "f(:\"red\")\nf(Kind::‸Red)", "DarkBlue", "f(:dark_blue)\nf(Kind::DarkBlue)"},
    {
      "class A\n  def initialize(size @n : Int32)\n    @n‸\n  end\nend\nA.new(size: 1)", "m",
      "class A\n  def initialize(size @m : Int32)\n    @m\n  end\nend\nA.new(size: 1)",
    },
    {"class S\nend\nx : ‸S? = nil", "T", "class T\nend\nx : T? = nil"},
    {"class S\nend\nx = [] of S‸?", "T", "class T\nend\nx = [] of T?"},
    {
      "module A\n  module B\n    class C\n    end\n  end\nend\nx : A::‸B::C? = nil", "D",
      "module A\n  module D\n    class C\n    end\n  end\nend\nx : A::D::C? = nil",
    },
    {
      "module A\n  module B\n    class C\n    end\n  end\nend\nA::B‸::C.new", "D",
      "module A\n  module D\n    class C\n    end\n  end\nend\nA::D::C.new",
    },
  }.each do |source, name, expected|
    it "writes #{expected.lines.last.inspect} for #{source.lines.last.inspect}" do
      renamed(source, name).should end_with(expected)
    end
  end

  {"Foo", "nil", "x?", "self", "x = 1", "if", "@x"}.each do |name|
    it "refuses #{name.inspect} as the name of a local" do
      renamed("x = 1\nx‸", name).should eq("#{name} is not a valid name")
    end
  end

  {"Foo", "nil", "if", "self"}.each do |name|
    it "refuses #{name.inspect} as the name of a method" do
      renamed("def f : Nil\nend\nf‸", name).should eq("#{name} is not a valid name")
    end
  end
end
