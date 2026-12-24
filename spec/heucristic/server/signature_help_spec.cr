require "../../spec_helper"

private PRELUDE = <<-CR
  class Place
  end

  class Trip
    def initialize(@from : Place, @to : Place) : Nil
    end

    def self.parse(text : String) : Trip
    end

    def leave(at hour : Int32, quietly : Bool = false) : Nil
    end

    def leave(place : Place, *others : Place) : String
    end

    private def hidden(x : Int32) : Nil
    end
  end

  struct Pair(T)
    def swap(value : T, &block : T -> Nil) : T
    end
  end

  def pair : Pair(Place)
  end

  def shout(text : String, *, times : Int32 = 1, loud = true) : String
  end

  def unwritten(x)
    x.what
  end

  def quiet : Nil
  end

  macro stamp(name, type)
  end

  CR

private def shown(body : String) : Array(String)?
  source = PRELUDE + body
  offset = source.index!('‸')
  before = source[0, offset]
  line = before.count('\n')
  character = before.size - (before.rindex('\n') || -1) - 1
  found = nil
  with_document(PRELUDE) do |client|
    client.change(DOCUMENT_URI, 2, [{"text" => source.delete('‸')}])
    result = client.signature_help(DOCUMENT_URI, line, character).result
    help = result.try(&.as_h?)
    found = described(help) if help
  end
  found
end

private def described(help : Hash(String, JSON::Any)) : Array(String)
  chosen = help["activeSignature"].as_i
  help["signatures"].as_a.map_with_index do |signature, index|
    label = signature["label"].as_s
    active = signature["activeParameter"]?.try(&.as_i?)
    if active
      start, stop = signature["parameters"][active]["label"].as_a.map(&.as_i)
      label = "#{label[0, start]}<#{label[start...stop]}>#{label[stop..]}"
    end
    index == chosen ? "* #{label}" : label
  end
end

private LEAVE = [
  "* leave(<at hour : Int32>, quietly : Bool = false) : Nil",
  "leave(<place : Place>, *others : Place) : String",
]

describe Heucristic::Server::Loop, "signature help" do
  {
    "Trip.parse(‸"                      => ["* parse(<text : String>) : Trip"],
    "Trip.parse(‸)"                     => ["* parse(<text : String>) : Trip"],
    "Trip.parse(\"a‸\")"                => ["* parse(<text : String>) : Trip"],
    "Trip.parse ‸\"a\""                 => ["* parse(<text : String>) : Trip"],
    "Trip.new(Place.new, ‸"             => ["* new(from : Place, <to : Place>) : Trip"],
    "def f(t : Trip)\n  t.leave(‸\nend" => LEAVE,
    "shout(\"a\", ‸)"                   => [
      "* shout(text : String, *, <times : Int32 = 1>, loud = true) : String",
    ],
    "shout(\"a\", loud: ‸)" => [
      "* shout(text : String, *, times : Int32 = 1, <loud = true>) : String",
    ],
    "shout(\"a\", loud: true, ‸" => [
      "* shout(text : String, *, <times : Int32 = 1>, loud = true) : String",
    ],
    "pair.swap(‸)"            => ["* swap(<value : Place>, &block : Place -> Nil) : Place"],
    "unwritten(‸)"            => ["* unwritten(<x>)"],
    "quiet(‸)"                => ["* quiet() : Nil"],
    "stamp(1, ‸)"             => ["* stamp(name, <type>)"],
    "shout(Trip.parse(‸), 1)" => ["* parse(<text : String>) : Trip"],
    "shout(\"𝒳\", times: ‸1)" => [
      "* shout(text : String, *, <times : Int32 = 1>, loud = true) : String",
    ],
    "Trip.new(\n  Place.new, # first\n  ‸\n)" => ["* new(from : Place, <to : Place>) : Trip"],
    "Trip.new(Place.new, ‸ # c\n)"            => ["* new(from : Place, <to : Place>) : Trip"],
    "Trip.parse(\"#,\" ‸)"                    => ["* parse(<text : String>) : Trip"],
    "shout(\"a\", bogus: ‸)"                  => [
      "* shout(text : String, *, times : Int32 = 1, loud = true) : String",
    ],
    "shout(\"a\", \"b\", ‸)" => [
      "* shout(text : String, *, times : Int32 = 1, loud = true) : String",
    ],
    "shout(\"#\", ‸)" => [
      "* shout(text : String, *, <times : Int32 = 1>, loud = true) : String",
    ],
    "shout(\n  ‸\n)" => [
      "* shout(<text : String>, *, times : Int32 = 1, loud = true) : String",
    ],
  }.each do |body, expected|
    it "shows #{expected[0].inspect} for #{body.inspect}" do
      shown(body).should eq(expected)
    end
  end

  it "chooses the overload the other arguments fit" do
    body = "def f(t : Trip)\n  t.leave(Place.new, ‸)\nend"
    shown(body).should eq([
      "leave(at hour : Int32, <quietly : Bool = false>) : Nil",
      "* leave(place : Place, <*others : Place>) : String",
    ])
  end

  {
    "Trip.parse(\"a\")‸", "Trip‸.parse(\"a\")", "x = 1‸", "Trip.new(Place.new, Place.new).hidden(‸",
    "unwritten(1).upcase(‸", "missing(‸", "quiet do\n  ‸\nend", "# Trip.parse(‸",
  }.each do |body|
    it "shows nothing for #{body.inspect}" do
      shown(body).should be_nil
    end
  end

  it "answers for the text being typed without disturbing the index" do
    with_document(PRELUDE + "Trip.parse(\n") do |client|
      line = PRELUDE.count('\n')
      client.signature_help(DOCUMENT_URI, line, 11).result.try(&.as_h?).should_not be_nil
      client.document_symbols(DOCUMENT_URI).result.to_json.should_not contain("zzheucristic")
      client.signature_help(DOCUMENT_URI, 999, 0).result.try(&.raw).should be_nil
    end
  end
end
