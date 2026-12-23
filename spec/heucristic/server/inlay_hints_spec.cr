require "../../spec_helper"

private SOURCE = <<-CR
  class Drink
    def price : Float64
    end
  end

  def find : Drink?
  end

  def each(& : Drink, Int32 ->) : Nil
  end

  def pair : {Drink, String}
  end

  def unwritten(x)
    x
  end

  def main(flag : Bool) : Nil
    plain = 1
    fresh = Drink.new
    if found = find
      other = found
    end
    price = found.price if found
    each { |drink, index| drink }
    each { |_, _ignored| nil }
    left, right = pair
    one, two = 1, find
    lost = unwritten(1)
    text = "𝒳"; wide = find
    price = nil if flag
    _hidden = find
    size = 0
    size += 1
  end
  CR

private def with_hints(enabled : Bool?, refresh : Bool = false, & : LspClient ->) : Nil
  client = LspClient.in_process
  client.initialize!("/tmp/heucristic-spec-empty", inlay_hints: enabled, refresh_hints: refresh)
  client.await_notification(Heucristic::Server::Notice::Indexed)
  client.open(DOCUMENT_URI, SOURCE)
  client.await_diagnostics
  yield client
  client.shutdown
end

private def shown(client : LspClient, first : Int32, last : Int32) : Array(String)
  lines = SOURCE.lines
  hints = client.inlay_hints(DOCUMENT_URI, first, last).result.try(&.as_a?) || Array(JSON::Any).new
  hints.map do |hint|
    at = hint["position"]
    hint["kind"].as_i.should eq(1)
    before = lines[at["line"].as_i].to_utf16[0, at["character"].as_i]
    "#{String.from_utf16(before).strip}#{hint["label"].as_s}"
  end
end

describe Heucristic::Server::Loop, "inlay hints" do
  it "shows the type of each local and block parameter whose value does not state it" do
    with_hints(true) do |client|
      shown(client, 0, SOURCE.lines.size).should eq([
        "if found: Drink | Nil",
        "other: Drink",
        "price: Float64",
        "each { |drink: Drink",
        "each { |drink, index: Int32",
        "left: Drink",
        "left, right: String",
        "one, two: Drink | Nil",
        "text = \"𝒳\"; wide: Drink | Nil",
      ])
    end
  end

  it "answers only for the lines asked about" do
    with_hints(true) do |client|
      shown(client, 21, 22).should eq(["if found: Drink | Nil", "other: Drink"])
    end
  end

  it "shows nothing while the text does not parse" do
    with_hints(true) do |client|
      client.change(DOCUMENT_URI, 2, [{"text" => "\n)\n" + SOURCE}])
      client.inlay_hints(DOCUMENT_URI, 0, 99).result.try(&.raw).should be_nil
    end
  end

  it "is off unless asked for" do
    {nil, false}.each do |setting|
      with_hints(setting) { |client| shown(client, 0, 99).should be_empty }
    end
  end

  it "advertises hints only when they are on" do
    {nil => false, false => false, true => true}.each do |setting, advertised|
      client = LspClient.in_process
      answer = client.initialize!("/tmp/heucristic-spec-empty", inlay_hints: setting)
      answer.result.try(&.["capabilities"]["inlayHintProvider"].as_bool).should eq(advertised)
      client.shutdown
    end
  end

  it "asks the editor to refresh once the index is ready, if the editor can" do
    with_hints(true, refresh: true) do |client|
      client.await_request.method.should eq("workspace/inlayHint/refresh")
    end
  end
end
