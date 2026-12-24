require "../../spec_helper"
require "../../support/renamed"

private PAIR = "class A\n  def foo : Int32\n    1\n  end\n\n  def bar : Int32\n    2\n  end\nend\n"

describe Heucristic::Server::Loop, "rename to a name that is taken" do
  {
    {"a = 1\nb = 2\na‸ + b", "b", "b already means something else here"},
    {"def y : Int32\n  1\nend\nx = 2\nx‸ + y", "y", "y already means something else here"},
    {"def f(a‸, b)\n  a\nend", "b", "b does not parse here"},
    {"x = 1\n[2].each { |y| x‸ + y }", "y", "y already means something else here"},
    {"def foo : Int32\n  1\nend\nbar = 2\nfoo‸ + bar", "bar", "bar is a local variable at a.cr:5"},
    {
      "def foo : Nil\nend\nbar = 2\n{% if flag?(:x) %}\n{% else %}\n  foo\n{% end %}\nfoo‸()",
      "bar", "bar is a local variable at a.cr:6",
    },
    {PAIR + "A.new.foo‸", "bar", "A#bar already exists"},
    {PAIR + "class B < A\n  def baz : Nil\n  end\nend\nB.new.baz‸", "bar", "A#bar already exists"},
    {PAIR + "class B < A\n  def baz : Nil\n  end\nend\nA.new.foo‸", "baz", "B#baz already exists"},
    {"class A\n  @a = 1\n  @b = 2\n  def f\n    @a‸\n  end\nend", "b", "@b in A already exists"},
    {"class A\n  getter a = 1\n  getter b = 2\nend\nA.new.a‸", "b", "A#b already exists"},
    {
      "class Foo‸\nend\nmodule M\n  class Bar\n  end\n  Foo.new\nend", "Bar",
      "Bar would be confused with M::Bar",
    },
    {
      "class Bar\nend\nmodule M\n  class Foo‸\n  end\n  Bar.new\nend", "Bar",
      "M::Bar would be confused with Bar",
    },
    {
      "class P\n  class Bar\n  end\nend\nclass Q < P\n  class Foo‸\n  end\nend\nQ::Bar.new", "Bar",
      "Q::Bar would be confused with P::Bar",
    },
    {
      "class Foo‸\nend\nclass Box(T)\n  def f : Foo\n    Foo.new\n  end\nend", "T",
      "T is a type variable where it is used",
    },
    {
      "class A\n  def ‸a=(v : Int32)\n  end\n\n  def b=(v : Int32)\n  end\nend", "b",
      "A#b= already exists",
    },
    {"class A‸\nend\nclass B\nend", "B", "B already exists"},
    {"enum Light\n  Red‸\n  Blue\nend", "Blue", "Light::Blue already exists"},
    {"@[Flags]\nenum Perm\n  Read\nend\nPerm::None‸", "Zero", "Perm::None is not written anywhere"},
  }.each do |source, name, reason|
    it "says #{reason.inspect} for #{source.lines.last.inspect}" do
      renamed(source, name).should eq(reason)
    end
  end

  {
    {"[1].each { |a‸| a }\n[1].each { |b| b }", "b", "[1].each { |b| b }\n[1].each { |b| b }"},
    {"a = 1\na‸ + b(2)", "b", "b = 1\nb + b(2)"},
    {"def f(a‸)\n  a\nend\nb = 1", "b", "def f(b)\n  b\nend\nb = 1"},
    {
      "class A\n  def foo : Nil\n  end\n  def bar(x) : Nil\n  end\nend\nA.new.foo‸", "bar",
      "class A\n  def bar : Nil\n  end\n  def bar(x) : Nil\n  end\nend\nA.new.bar",
    },
    {
      "class A\n  def ‸foo : Nil\n  end\n\n  def self.bar : Nil\n  end\nend", "bar",
      "class A\n  def bar : Nil\n  end\n\n  def self.bar : Nil\n  end\nend",
    },
    {
      "class A\n  def ‸foo(x) : Nil\n  end\n\n  def foo=(x)\n  end\nend", "bar",
      "class A\n  def bar(x) : Nil\n  end\n\n  def foo=(x)\n  end\nend",
    },
    {
      "class Bar\nend\nmodule M\n  class Foo‸\n  end\n  Foo.new\nend\nBar.new", "Bar",
      "class Bar\nend\nmodule M\n  class Bar\n  end\n  Bar.new\nend\nBar.new",
    },
    {
      "class Foo‸\nend\nmodule M\n  class Bar\n  end\n  ::Foo.new\nend\nM::Bar.new", "Bar",
      "class Bar\nend\nmodule M\n  class Bar\n  end\n  ::Bar.new\nend\nM::Bar.new",
    },
    {"def foo : Nil\nend\nbar = 2\nfoo‸()", "bar", "def bar : Nil\nend\nbar = 2\nbar()"},
    {"class A\n  @a = 1‸\n  @a‸\nend".sub("1‸", "1"), "a", "class A\n  @a = 1\n  @a\nend"},
  }.each do |source, name, expected|
    it "allows #{name.inspect} for #{source.lines.last.inspect}" do
      renamed(source, name).should eq(expected)
    end
  end

  it "renames a parameter that assigns an instance variable with every read of it" do
    source = <<-'CR'
      class A
        def initialize(@size : Int32)
          @double = size * 2
        end

        def size : String
          "#{@size}"
        end
      end
      CR
    expected = source.gsub("@size", "@width").sub("size * 2", "width * 2")
    {"@size : Int32", "size * 2", "@size}"}.each do |place|
      at = source.index!(place) + place.index!("size")
      renamed(source.insert(at, '‸'), "width").should eq(expected)
    end
  end

  it "renames a reader and its setter together however they are written" do
    source = <<-CR
      class A
        getter size : Int32 = 1

        def size=(value : Int32) : Nil
        end

        def name : String
          "a"
        end

        def name=(value : String) : Nil
        end
      end

      a = A.new
      a.size += 1
      a.name += "b"
      CR
    renamed(source.sub("a.size", "a.siz‸e"), "count").should eq(source.gsub("size", "count"))
    renamed(source.sub("a.name", "a.nam‸e"), "title").should eq(source.gsub("name", "title"))
    setter = source.sub("def name=", "def ‸name=")
    renamed(setter, "title=").should eq(source.gsub("name", "title"))
  end

  it "renames every method one call can reach" do
    source = <<-CR
      class A
        def foo : Nil
        end
      end

      class B
        def foo : Nil
        end
      end

      class C
        def foo : Nil
        end
      end

      def f(either : A | B, only : A) : Nil
        either.foo
        only.foo
        C.new.foo
      end
      CR
    expected = source.gsub("foo", "bar").sub("class C\n  def bar", "class C\n  def foo")
      .sub("C.new.bar", "C.new.foo")
    renamed(source.sub("only.foo", "only.fo‸o"), "bar").should eq(expected)
  end

  it "leaves a named argument that another overload may take" do
    source = <<-CR
      class A
        def foo(x : Int32) : Nil
          x
        end

        def foo(x : String) : Nil
        end
      end

      def f(a : A, v) : Nil
        a.foo(x: 1)
        a.foo(x: v)
      end
      CR
    expected = source.sub("x : Int32) : Nil\n    x", "y : Int32) : Nil\n    y").sub("x: 1", "y: 1")
    renamed(source.sub("Nil\n    x", "Nil\n    x‸"), "y").should eq(expected)
  end
end
