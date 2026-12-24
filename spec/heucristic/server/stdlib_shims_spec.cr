require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

private TYPED = {
  {"[1].sum(0) { 1.5 }", "Int32 | Float64"},
  {"[1].sum(Time::Span.zero) { |x| x.seconds }", "Time::Span"},
  {"pp(\"text\")", "String"},
  {"File.tempname(\"prefix\", \"suffix\")", "String"},
  {"\"text\".colorize(:red).toggle(true)", "Colorize::Object(String)"},
  {"ARGV", "Array(String)"},
  {"PROGRAM_NAME", "String"},
  {"STDOUT.as(IO).flush", "Nil | IO"},
  {"HTTP::Server.new([] of HTTP::Handler).listen(\"localhost\", 80)", "Nil"},
  {"Crystal::Loader::LoadError.new(\"text\").message", "String"},
  {"Crystal::Include.new(Crystal::Nop.new).end_location", "Crystal::Location | Nil"},
}

describe Heucristic::Server::Loop, "stdlib methods typed by a shim" do
  it "types each call as the compiler does" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty", stdlib: true)
    client.await_notification(Notice::Indexed, 60.seconds)
    uri = "file:///tmp/heucristic-spec/stdlib_shims.cr"
    client.open(uri, TYPED.map_with_index { |(call, _), index| "v#{index} = #{call}\n" }.join)
    client.await_diagnostics

    typed = TYPED.map_with_index do |(call, _), index|
      hover = hover_text(client.hover(uri, index, 0)).to_s
      {call, hover.lchop("```crystal\n").rchop("\n```")}
    end
    typed.should eq(TYPED)
    client.shutdown
  end
end
