require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

private TYPED = {
  {"7.divmod(2)", "Tuple(Int32, Int32)"},
  {"7_i64.divmod(2)", "Tuple(Int64, Int64)"},
  {"7.5.divmod(2)", "Tuple(Float64, Float64)"},
  {"ENV.to_h", "Hash(String, String)"},
  {"{\"a\" => 1}.fetch(\"b\", default: 'c')", "Int32 | Char"},
  {"[1].each.with_index(offset: 1_i64).first", "Tuple(Int32, Int64)"},
  {"[1].each.with_index.first", "Tuple(Int32, Int32)"},
  {"[{:a, 1}].to_h", "Hash(Symbol, Int32)"},
  {"{\"a\" => 1}.dig?(\"a\")", "Int32 | Nil"},
  {"{\"a\" => {\"b\" => 1}}.dig?(\"a\", \"b\")", "Int32 | Nil"},
  {"{\"a\" => {\"b\" => 1}}.dig(\"a\", \"b\")", "Int32"},
  {"{\"a\" => [1.5]}.dig?(\"a\", 0)", "Float64 | Nil"},
  {"[{\"a\" => 'c'}].dig?(0, \"a\")", "Char | Nil"},
  {"Hash(String, Hash(String, Int32)?).new.dig?(\"a\", \"b\")", "Int32 | Nil"},
}

private UNKNOWN = {
  "{\"a\" => {\"b\" => 1}}.dig?(*{\"a\", \"b\"})",
  "[[1]].dig?(*{0, 0})",
  "7.divmod(missing)",
}

describe Heucristic::Server::Loop, "stdlib methods typed from the receiver and arguments" do
  it "types each call as the compiler does, and none it cannot follow" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty", stdlib: true)
    client.await_notification(Notice::Indexed, 60.seconds)
    uri = "file:///tmp/heucristic-spec/computed_types.cr"
    calls = TYPED.map(&.[0]).to_a + UNKNOWN.to_a
    client.open(uri, calls.map_with_index { |call, index| "v#{index} = #{call}\n" }.join)
    client.await_diagnostics

    hovers = calls.map_with_index do |_, index|
      hover_text(client.hover(uri, index, 0)).to_s.lchop("```crystal\n").rchop("\n```")
    end
    client.shutdown
    calls.zip(hovers).first(TYPED.size).should eq(TYPED.to_a)
    hovers.last(UNKNOWN.size).each(&.should(contain("unknown")))
  end
end
