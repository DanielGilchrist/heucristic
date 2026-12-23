require "../../spec_helper"

private def renamed(marked : String) : String
  source = marked.sub('‸', "")
  before = marked[0, marked.index!('‸')]
  line = before.count('\n')
  character = before.size - (before.rindex('\n') || -1) - 1
  result = source
  with_document(source) do |client|
    edits = client.rename(DOCUMENT_URI, line, character, "zz").result.try(&.as_h?)
    next unless edits

    result = applied(source, edits["changes"].as_h.first_value.as_a)
  end
  result
end

private def applied(source : String, edits : Array(JSON::Any)) : String
  lines = source.lines
  edits.reverse_each do |edit|
    start = edit["range"]["start"]
    row = start["line"].as_i
    line = lines[row]
    lines[row] = line[0, start["character"].as_i] + edit["newText"].as_s +
                 line[edit["range"]["end"]["character"].as_i..]
  end
  lines.join('\n')
end

describe Heucristic::Server::Loop, "renaming a local" do
  {
    "def f(‸a : Int32, b = a)\n  a + 1\nend"    => "def f(zz : Int32, b = zz)\n  zz + 1\nend",
    "def f(a)\n  [1].each { |a| a }\n  ‸a\nend" => "def f(zz)\n  [1].each { |a| a }\n  zz\nend",
    "def f(a)\n  [1].each { |a| ‸a }\n  a\nend" => "def f(a)\n  [1].each { |zz| zz }\n  a\nend",
    "def f(at a)\n  ‸a\nend\nf(at: 1)"          => "def f(at zz)\n  zz\nend\nf(at: 1)",
    "def f(a)\n  a\nend\n‸a = 1\nputs a"        => "def f(a)\n  a\nend\nzz = 1\nputs zz",
    "[1].each { a = 1; a }\n‸a = 2\na"          => "[1].each { a = 1; a }\nzz = 2\nzz",
    "‸a = 2\n[1].each { a = 1 }\na"             => "zz = 2\n[1].each { zz = 1 }\nzz",
    "a = 2\ng = ->(a : Int32) { ‸a }\na"        => "a = 2\ng = ->(zz : Int32) { zz }\na",
    "a = 2\ng = ->(b : Int32) { ‸a }\na"        => "zz = 2\ng = ->(b : Int32) { zz }\nzz",
    "def f\n  1\nrescue a\n  \"\#{‸a}\"\nend"   => "def f\n  1\nrescue zz\n  \"\#{zz}\"\nend",
    "def f(&a : Int32 ->)\n  ‸a.call(1)\nend"   => "def f(&zz : Int32 ->)\n  zz.call(1)\nend",
    "def f(*a, **b)\n  ‸a\nend"                 => "def f(*zz, **b)\n  zz\nend",
    "‸a, b = 1, 2\na += b"                      => "zz, b = 1, 2\nzz += b",
    "x.each { |(a, b), c| ‸a + b }\na = 1"      => "x.each { |(zz, b), c| zz + b }\na = 1",
    "class A\n  a = 1\n  ‸a\nend\na = 2"        => "class A\n  zz = 1\n  zz\nend\na = 2",
  }.each do |source, expected|
    it "renames only what #{source.inspect} binds together" do
      renamed(source).should eq(expected)
    end
  end

  it "renames the argument callers name, but not one of another method" do
    source = <<-CR
      class A
        def initialize(size : Int32)
        end

        def go(‸size : Int32) : Nil
          size
        end
      end

      def go(size)
      end

      A.new(size: 1).go(size: 2)
      go(size: 3)
      CR
    renamed(source).should eq(source.sub("‸size : Int32", "zz : Int32")
      .sub("    size\n", "    zz\n").sub("go(size: 2)", "go(zz: 2)"))
  end

  it "renames the argument a constructor's callers name" do
    source = "class A\n  def initialize(‸size : Int32)\n  end\nend\nA.new(size: 1)"
    renamed(source).should eq("class A\n  def initialize(zz : Int32)\n  end\nend\nA.new(zz: 1)")
  end

  it "keeps the @ when renaming from an instance variable parameter" do
    source = "class A\n  def initialize(‸@size : Int32)\n  end\n\n  def f\n    @size\n  end\nend"
    renamed(source).should eq(source.delete('‸').gsub("@size", "@zz"))
  end

  it "leaves a parameter out of its references unless the declaration is wanted" do
    with_document("def f(a)\n  a\nend\n") do |client|
      {false => [1], true => [0, 1]}.each do |wanted, lines|
        found = client.references(DOCUMENT_URI, 1, 2, wanted).result.try(&.as_a?)
        found.try(&.map(&.["range"]["start"]["line"].as_i).sort!).should eq(lines)
      end
    end
  end
end
