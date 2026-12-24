require "../../spec_helper"

private SOURCE = <<-CR
  module Shop
    class Item
      def initialize(@size : Int32)
      end

      def size=(value : Int32) : Nil
        @size = value
      end

      def +(other : Item) : Item
        self
      end
    end
  end

  item = Shop::Item.new(1)
  item.size = 2
  puts "text"
  CR

private def prepared(text : String) : String
  offset = SOURCE.index!(text)
  line = SOURCE[0, offset].count('\n')
  character = offset - (SOURCE.rindex('\n', offset - 1) || -1) - 1
  shown = "nothing"
  with_document(SOURCE) do |client|
    response = client.prepare_rename(DOCUMENT_URI, line, character)
    if (failure = response.error)
      shown = failure["message"].as_s
    elsif (found = response.result.try(&.as_h?))
      range = found["range"]
      from = range["start"]["character"].as_i
      to = range["end"]["character"].as_i
      SOURCE.lines[line][from...to].should eq(found["placeholder"].as_s)
      shown = "#{line}:#{from} #{found["placeholder"]}"
    end
  end
  shown
end

describe Heucristic::Server::Loop, "prepare rename" do
  {
    "@size : Int32" => "2:19 @size",
    "size = value"  => "6:6 @size",
    "size=("        => "5:8 size",
    "size = 2"      => "16:5 size",
    "value : Int32" => "5:14 value",
    "Shop::Item"    => "15:7 Shop",
    "Item.new"      => "15:13 Item",
    "item = "       => "15:0 item",
    "initialize"    => "a constructor cannot be renamed",
    "+("            => "an operator cannot be renamed",
    "self"          => "self cannot be renamed",
    " = Shop"       => "15:0 item",
    "text"          => "nothing",
  }.each do |text, expected|
    it "answers #{expected.inspect} at `#{text}`" do
      prepared(text).should eq(expected)
    end
  end

  {true, false}.each do |supported|
    it "#{supported ? "offers" : "does not offer"} it when the editor's support is #{supported}" do
      client = LspClient.in_process
      answer = client.initialize!("/tmp/heucristic-spec-empty", prepare_rename: supported)
      provider = answer.result.try(&.["capabilities"]["renameProvider"])
      expected = supported ? JSON.parse(%({"prepareProvider": true})) : JSON::Any.new(true)
      provider.should eq(expected)
      client.shutdown
    end
  end
end
