require "../../spec_helper"

private SOURCE = <<-CR
  module Shop
    class Item
      LIMIT = 1

      def go : Item
        Shop::Item.new
      end
    end
  end

  module Other
    module Shop
    end
  end

  class Shop::Order < Shop::Item
  end

  def find(item : ::Shop::Item, all : Array(Shop::Item)) : Shop::Item?
    puts Shop::Item::LIMIT
    item.as(Shop::Item)
  end
  CR

private def renamed(text : String, inside : String, name : String) : String
  line = SOURCE.lines.index!(&.includes?(text))
  character = SOURCE.lines[line].index!(inside)
  lines = SOURCE.lines
  with_document(SOURCE) do |client|
    edits = client.rename(DOCUMENT_URI, line, character, name).result.try(&.as_h?)
    next unless edits

    edits["changes"].as_h.first_value.as_a.reverse_each do |edit|
      row = edit["range"]["start"]["line"].as_i
      from = edit["range"]["start"]["character"].as_i
      to = edit["range"]["end"]["character"].as_i
      lines[row] = lines[row][0, from] + edit["newText"].as_s + lines[row][to..]
    end
  end
  lines.join('\n')
end

describe Heucristic::Server::Loop, "renaming a type inside a path" do
  it "renames a module wherever a path goes through it" do
    expected = SOURCE.gsub("Shop", "Store").sub("  module Store\n", "  module Shop\n")
    renamed("module Shop", "Shop", "Store").should eq(expected)
    renamed("puts Shop", "Shop", "Store").should eq(expected)
    renamed("class Shop::Order", "Shop", "Store").should eq(expected)
  end

  it "renames a class in the middle of a path" do
    expected = SOURCE.gsub("Item", "Thing")
    renamed("class Item", "Item", "Thing").should eq(expected)
    renamed("puts Shop", "Item", "Thing").should eq(expected)
  end

  it "forgets every segment of a path once the text changes" do
    with_document(SOURCE) do |client|
      client.change(DOCUMENT_URI, 2, [{"text" => "module Shop\n  class Item\n  end\nend\n"}])
      found = client.references(DOCUMENT_URI, 0, 7).result.try(&.as_a?)
      (found || Array(JSON::Any).new).should be_empty
    end
  end
end
