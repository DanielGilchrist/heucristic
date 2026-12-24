require "../../spec_helper"
require "../../support/renamed"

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

private def through(text : String, inside : String, name : String) : String
  at = SOURCE.index!(inside, SOURCE.index!(text))
  renamed(SOURCE.insert(at, '‸'), name)
end

describe Heucristic::Server::Loop, "renaming a type inside a path" do
  it "renames a module wherever a path goes through it" do
    expected = SOURCE.gsub("Shop", "Store").sub("  module Store\n", "  module Shop\n")
    through("module Shop", "Shop", "Store").should eq(expected)
    through("puts Shop", "Shop", "Store").should eq(expected)
    through("class Shop::Order", "Shop", "Store").should eq(expected)
  end

  it "renames a class in the middle of a path" do
    expected = SOURCE.gsub("Item", "Thing")
    through("class Item", "Item", "Thing").should eq(expected)
    through("puts Shop", "Item", "Thing").should eq(expected)
  end

  it "forgets every segment of a path once the text changes" do
    with_document("module Shop\n  class Item\n  end\nend\nShop::Item.new\n") do |client|
      client.references(DOCUMENT_URI, 0, 7).result.try(&.as_a?).try(&.size).should eq(1)
      client.change(DOCUMENT_URI, 2, [{"text" => "module Shop\n  class Item\n  end\nend\n"}])
      found = client.references(DOCUMENT_URI, 0, 7).result.try(&.as_a?)
      (found || Array(JSON::Any).new).should be_empty
    end
  end
end
