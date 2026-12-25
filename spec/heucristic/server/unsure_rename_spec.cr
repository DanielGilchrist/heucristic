require "../../spec_helper"

private ROOT = "/tmp/heucristic-spec-empty"

private DRINK = "class Drink\n  def price : Int32\n    1\n  end\nend\n\nDrink.new.price\n"

private def warnings(files : Hash(String, String), root : String = ROOT) : Array(String)
  client = LspClient.in_process
  client.initialize!(root)
  client.await_notification(Heucristic::Server::Notice::Indexed)
  files.each { |path, text| client.open("file://#{ROOT}/#{path}", text) }
  drink = "file://#{ROOT}/src/drink.cr"
  client.open(drink, DRINK)
  client.prepare_rename(drink, 1, 6)
  client.rename(drink, 1, 6, "cost").error.should be_nil
  client.open("file://#{ROOT}/src/marker.cr", "1")
  sent = client.notifications_until_diagnostics("file://#{ROOT}/src/marker.cr")
  client.shutdown
  shown = sent.select(&.method.==("window/showMessage"))
  shown.map { |notification| notification.params.try(&.["message"].as_s) || "" }
end

describe Heucristic::Server::Unsure do
  it "says nothing when every call has a type" do
    warnings({"src/a.cr" => "def f(drink : Drink)\n  drink.price\nend\n"}).should be_empty
  end

  it "warns once about a call it cannot place, whatever the project calls it on" do
    found = warnings({"src/a.cr" => "def f(drink)\n  drink.price\n  drink.price(1)\nend\n"})
    found.should eq([
      "1 place left unchanged that may need the new name too: src/a.cr:2",
    ])
  end

  {"#{ROOT}/", "/tmp/./heucristic-spec-empty"}.each do |root|
    it "finds the project's files when the client writes the root as #{root}" do
      found = warnings({"src/a.cr" => "def f(drink)\n  drink.price\nend\n"}, root)
      found.should eq([
        "1 place left unchanged that may need the new name too: src/a.cr:2",
      ])
    end
  end

  it "lists three and counts the rest" do
    calls = "  drink.price\n" * 5
    found = warnings({"src/a.cr" => "def f(drink)\n#{calls}end\n"})
    found.should eq([
      "5 places left unchanged that may need the new name too: " \
      "src/a.cr:2, src/a.cr:3, src/a.cr:4, 2 more",
    ])
  end

  it "does not count a shard's calls" do
    warnings({"lib/shard/a.cr" => "def f(drink)\n  drink.price\nend\n"}).should be_empty
  end

  it "lists what names the method without calling it" do
    text = <<-CR
      class Shelf
        @drink = Drink.new
        delegate price, to: @drink
      end

      def f(drink : Drink) : Nil
        drink.price if drink.responds_to?(:price)
        ->drink.price
      end
      CR
    warnings({"src/a.cr" => text}).should eq([
      "3 places left unchanged that may need the new name too: " \
      "src/a.cr:7, src/a.cr:8, src/a.cr:3",
    ])
  end

  it "lists a file that names only one of the methods renamed together" do
    client = LspClient.in_process
    client.initialize!(ROOT)
    client.await_notification(Heucristic::Server::Notice::Indexed)
    cup = "file://#{ROOT}/src/cup.cr"
    client.open(cup, <<-CR)
      class Cup
        def size=(size : Int32) : Int32
          size
        end

        def size : Int32
          1
        end
      end
      CR
    client.open("file://#{ROOT}/src/a.cr", <<-CR)
      def f(cup : Cup) : Bool
        cup.responds_to?(:size)
      end
      CR
    client.rename(cup, 1, 6, "volume").error.should be_nil
    client.open("file://#{ROOT}/src/marker.cr", "1")
    sent = client.notifications_until_diagnostics("file://#{ROOT}/src/marker.cr")
    client.shutdown

    shown = sent.select(&.method.==("window/showMessage"))
    shown.map(&.params.try(&.["message"].as_s)).should eq([
      "1 place left unchanged that may need the new name too: src/a.cr:2",
    ])
  end

  it "lists a bare name given to one of the project's macros" do
    text = "macro show(name)\nend\n\nclass Drink\n  show price\nend\n"
    warnings({"src/a.cr" => text}).should eq([
      "1 place left unchanged that may need the new name too: src/a.cr:5",
    ])
  end

  it "lists what macro code may expand to a call of the method" do
    text = <<-CR
      macro show(drink)
        {{ drink }}.price # the price
        price: 1 # price of {{ drink }}
      end

      class Other
        def price : Int32
          1
        end
      end

      def f(price : Int32, drink : Drink) : Nil
        {% if flag?(:never) %}
          drink.price
        {% else %}
          drink.price
          Other.new.price
          price + 1
        {% end %}
      end
      CR
    warnings({"src/a.cr" => text}).should eq([
      "2 places left unchanged that may need the new name too: src/a.cr:2, src/a.cr:14",
    ])
  end

  it "lists a local that a branch may use where it cannot tell" do
    client = LspClient.in_process
    client.initialize!(ROOT)
    client.await_notification(Heucristic::Server::Notice::Indexed)
    uri = "file://#{ROOT}/src/a.cr"
    branch = "{% for op in [:+, :-] %} x {{ op.id }} x {% end %}"
    client.open(uri, "def f(x)\n  x\n  #{branch}\nend\n\ndef g(x)\n  #{branch}\nend\n")
    client.rename(uri, 1, 2, "y").error.should be_nil
    client.open("file://#{ROOT}/src/marker.cr", "1")
    sent = client.notifications_until_diagnostics("file://#{ROOT}/src/marker.cr")
    client.shutdown
    shown = sent.select(&.method.==("window/showMessage"))
    shown.map(&.params.try(&.["message"].as_s)).should eq([
      "1 place left unchanged that may need the new name too: src/a.cr:3",
    ])
  end
end
