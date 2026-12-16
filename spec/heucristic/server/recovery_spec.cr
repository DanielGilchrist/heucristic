require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

private MARKER = "§"

private def completion_labels_at(source : String) : Array(String)
  before, _, after = source.partition(MARKER)
  line = before.count('\n')
  column = before.size - (before.rindex('\n') || -1) - 1
  uri = "file:///tmp/heucristic-spec/recovery.cr"

  client = LspClient.in_process
  client.initialize!("/tmp/heucristic-spec-empty", stdlib: true)
  client.await_notification(Notice::Indexed, 60.seconds)
  client.open(uri, before + after)
  client.await_diagnostics
  items = client.completion(uri, line, column).result.try(&.as_h?).try(&.["items"]?).try(&.as_a?)
  client.shutdown
  (items || Array(JSON::Any).new).compact_map { |item| item["label"]?.try(&.as_s?) }
end

describe Heucristic::Server::Loop, "completion while the file does not parse" do
  cases = {
    {
      "a do block with no end",
      "grid = [[1]]\ngrid.each do |row|\n  row.each do |column|\n    column.§",
      "to_s",
    },
    {"a def with no end", "def run\n  name = \"abc\"\n  name.§", "size"},
    {"a class and a def with no ends", "class Box\n  def run\n    total = 1\n    total.§", "to_s"},
    {"an if with no end", "name = \"abc\"\nif name.size > 1\n  name.§", "size"},
    {"a while with no end", "name = \"abc\"\nwhile true\n  name.§", "size"},
    {"a case with no end", "name = \"abc\"\ncase 1\nwhen 1\n  name.§", "size"},
    {"a begin with no end", "name = \"abc\"\nbegin\n  name.§", "size"},
    {
      "an unclosed hash brace below the cursor",
      "name = \"abc\"\nname.§\nvalues = {\n  \"a\" => 1,",
      "size",
    },
    {"an unclosed paren below the cursor", "name = \"abc\"\nname.§\nputs(1,\n  2", "size"},
    {"an unclosed bracket below the cursor", "name = \"abc\"\nname.§\nnums = [1, 2", "size"},
    {
      "an unclosed block brace below the cursor",
      "name = \"abc\"\nname.§\n[1].map { |x|\n  x",
      "size",
    },
    {
      "an unterminated string below the cursor",
      "name = \"abc\"\nname.§\nlabel = \"oops\n  more",
      "size",
    },
    {
      "an unterminated heredoc below the cursor",
      "name = \"abc\"\nname.§\ntext = <<-EOS\n  hi\n",
      "size",
    },
    {"a trailing plus below the cursor", "name = \"abc\"\nname.§\ntotal = 1 +", "size"},
    {"a trailing equals below the cursor", "name = \"abc\"\nname.§\nlater =", "size"},
    {"a trailing comma in a call below the cursor", "name = \"abc\"\nname.§\nputs(1,", "size"},
    {"an arrow with no body below the cursor", "name = \"abc\"\nname.§\nf = ->", "size"},
    {"a def missing its end far above the cursor",
     "class Box\n  def one\n    1\n\n" +
     "  def two\n    name = \"abc\"\n    name.§\n  end\nend", "size"},
    {"an unclosed call argument above an end", "def run\n  puts(Ti§\nend\n", "Time"},
    {
      "an unclosed call argument inside nested ends",
      "module App\n  struct Roster\n    def run : Nil\n      on(Ti§\n    end\n  end\nend\n",
      "Time",
    },
    {"several missing ends and a missing paren at once",
     "class Box\n  def run\n    name = \"abc\"\n" + "    [1].each do |x|\n      name.§", "size"},
  }

  cases.each do |(description, source, expected)|
    it "completes inside #{description}" do
      completion_labels_at(source).should contain(expected)
    end
  end
end

describe Heucristic::Server::Loop, "features while the file does not parse" do
  uri = "file:///tmp/heucristic-spec/recovery_hover.cr"
  source = "def run\n  name = \"abc\"\n  name.size\n"

  it "answers hover from the repaired tree" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty", stdlib: true)
    client.await_notification(Notice::Indexed, 60.seconds)
    client.open(uri, source)
    client.await_diagnostics

    hover_text(client.hover(uri, 2, 3)).to_s.should contain("String")
    client.shutdown
  end

  it "still reports the syntax error and no warnings from the repaired code" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty", stdlib: true)
    client.await_notification(Notice::Indexed, 60.seconds)
    client.open(uri, source)

    diagnostics = client.await_diagnostics(uri) do |found|
      found.any? { |entry| entry["source"].as_s == "heucristic" }
    end
    diagnostics.all? { |entry| entry["source"].as_s == "heucristic" }.should be_true
    diagnostics[0]["message"].as_s.should contain("end")
    client.shutdown
  end
end
