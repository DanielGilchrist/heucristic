require "../../spec_helper"

private URI_TARGETS = "file:///tmp/heucristic-spec/multi_assign.cr"

private TYPED = {
  {"*rest, last = {1, \"a\", 'c'}", {"rest" => "Tuple(Int32, String)", "last" => "Char"}},
  {"first, *others = {1, \"a\", 'c'}", {"first" => "Int32", "others" => "Tuple(String, Char)"}},
  {
    "a, *b, c = 1, \"a\", 'c', 2.5",
    {"a" => "Int32", "b" => "Tuple(String, Char)", "c" => "Float64"},
  },
  {"f, *g = 1, \"x\"", {"f" => "Int32", "g" => "Tuple(String)"}},
  {"h, *i, j = {1, 'c'}", {"h" => "Int32", "i" => "Tuple()", "j" => "Char"}},
  {"*k = 1, 2", {"k" => "Tuple(Int32, Int32)"}},
  {"l, m = {1, 'c'}", {"l" => "Int32", "m" => "Char"}},
  {"*n, o = [\"a\"]", {"n" => "Array(String)", "o" => "String"}},
  {"*q = [1]", {"q" => "Array(Int32)"}},
  {"r = 1; r, *s = \"a\", 'c'; r", {"r$" => "String", "s = " => "Tuple(Char)"}},
}

private def definition_of(client : LspClient, line : Int32, column : Int32) : {Int32, Int32}?
  found = client.definition(URI_TARGETS, line, column).result.try(&.as_a?)
  start = found.try(&.first?).try(&.["range"]["start"])
  return unless start

  {start["line"].as_i, start["character"].as_i}
end

describe Heucristic::Server::Loop, "multiple assignment" do
  it "types every target as the compiler does, splats included" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty", stdlib: true)
    client.await_notification(Heucristic::Server::Notice::Indexed, 60.seconds)
    client.open(URI_TARGETS, TYPED.join('\n', &.[0]))
    client.await_diagnostics

    TYPED.each_with_index do |(source, targets), line|
      targets.each do |name, type|
        column = source.index(/\b#{name}/) || raise "no #{name} in #{source}"
        text = hover_text(client.hover(URI_TARGETS, line, column)).to_s
        "#{name}: #{text}".should eq("#{name}: ```crystal\n#{type}\n```")
      end
    end
    client.shutdown
  end

  it "jumps from a use to a splat target, an out variable or an annotation's own name" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty")
    client.await_notification(Heucristic::Server::Notice::Indexed)
    client.open(URI_TARGETS, <<-CR)
      annotation Marked; end

      def run(list : Array(String))
        *rest, last = list
        rest
        LibC.fstat(1, out stat)
        stat
      end
      CR
    client.await_diagnostics

    definition_of(client, 0, 12).should eq({0, 11})
    definition_of(client, 4, 3).should eq({3, 3})
    definition_of(client, 6, 3).should eq({5, 20})
    client.shutdown
  end

  it "completes splat targets and out variables" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty")
    client.await_notification(Heucristic::Server::Notice::Indexed)
    client.open(URI_TARGETS, <<-CR)
      def run(list : Array(String))
        *gathered_all, last = list
        LibC.fstat(1, out gathered_stat)
        gathered
      end
      CR
    client.await_diagnostics
    items = client.completion(URI_TARGETS, 3, 10).result.try(&.["items"].as_a) || raise "no items"
    labels = items.map(&.["label"].as_s)
    labels.should contain("gathered_all")
    labels.should contain("gathered_stat")
    client.shutdown
  end
end
