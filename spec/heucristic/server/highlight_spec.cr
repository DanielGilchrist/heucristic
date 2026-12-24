require "../../spec_helper"

private SOURCE = <<-CR
  class Cart
    LIMIT = 9
    @count : Int32 = 0

    def add(amount : Int32) : Nil
      total = amount
      total += @count
      @count = total if total < LIMIT
      [1].each { |amount| amount }
    end

    def count : Int32
      @count
    end
  end

  class Small < Cart
    def reset : Nil
      @count = 0
    end
  end

  cart = Cart.new
  cart.add(1)
  cart.add(cart.count)
  CR

private def shown(client : LspClient, text : String) : Array(String)
  offset = SOURCE.index!(text)
  line = SOURCE[0, offset].count('\n')
  character = offset - (SOURCE.rindex('\n', offset - 1) || -1) - 1
  found = client.highlights(DOCUMENT_URI, line, character).result.try(&.as_a?)
  shown = (found || Array(JSON::Any).new).map do |highlight|
    start = highlight["range"]["start"]
    finish = highlight["range"]["end"]["character"].as_i
    row = start["line"].as_i
    kind = LSProtocol::DocumentHighlightKind.new(highlight["kind"].as_i.to_u32)
    {row, start["character"].as_i, SOURCE.lines[row][start["character"].as_i...finish], kind}
  end
  shown.sort_by! { |row, column| {row, column} }.map do |row, column, name, kind|
    "#{row}:#{column} #{name} #{kind}"
  end
end

describe Heucristic::Server::Loop, "document highlight" do
  {
    "total = amount" => [
      "5:4 total Write", "6:4 total Write", "7:13 total Read", "7:22 total Read",
    ],
    " = amount" => [
      "5:4 total Write", "6:4 total Write", "7:13 total Read", "7:22 total Read",
    ],
    "amount : Int32" => ["4:10 amount Write", "5:12 amount Read"],
    "amount }"       => ["8:16 amount Write", "8:24 amount Read"],
    "@count = total" => [
      "2:2 @count Write", "6:13 @count Read", "7:4 @count Write", "12:4 @count Read",
      "18:4 @count Write",
    ],
    "LIMIT\n"  => ["1:2 LIMIT Text", "7:30 LIMIT Text"],
    "Cart.new" => ["0:6 Cart Text", "16:14 Cart Text", "22:7 Cart Text"],
    "add(1)"   => ["4:6 add Text", "23:5 add Text", "24:5 add Text"],
    "1]"       => Array(String).new,
  }.each do |text, expected|
    it "marks #{expected.size} places from `#{text.strip}`" do
      with_document(SOURCE) { |client| shown(client, text).should eq(expected) }
    end
  end

  it "stays inside the file" do
    with_document(SOURCE) do |client|
      client.open("file:///tmp/heucristic-spec-empty/other.cr", "Cart.new.add(2)\n")
      client.await_diagnostics
      shown(client, "add(1)").size.should eq(3)
    end
  end

  it "answers nothing while the text does not parse" do
    with_document(SOURCE) do |client|
      client.change(DOCUMENT_URI, 2, [{"text" => "\n)\n#{SOURCE}"}])
      client.highlights(DOCUMENT_URI, 24, 0).result.try(&.raw).should be_nil
    end
  end
end
