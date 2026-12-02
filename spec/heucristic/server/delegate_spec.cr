require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

describe Heucristic::Server::Loop, "delegate" do
  input_uri = "file:///tmp/heucristic-spec/delegate_input.cr"
  source = <<-'CR'
    class Input
      @text : String

      def initialize(text : String)
        @text = text.chomp
      end

      delegate :lines, :chars, to: @text
    end

    input = Input.new("a\nb")
    input.chars
    CR

  it "answers a delegated call from the target ivar" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty", stdlib: true)
    client.await_notification(Notice::Indexed, 60.seconds)
    client.open(input_uri, source)
    client.await_diagnostics

    hover_text(client.hover(input_uri, 11, 7)).to_s.should contain("Array(Char)")
    client.shutdown
  end

  it "keeps the delegated target after completing on its ivar" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty", stdlib: true)
    client.await_notification(Notice::Indexed, 60.seconds)
    client.open(input_uri, source)
    client.await_diagnostics

    client.completion(input_uri, 7, 32)

    text = hover_text(client.hover(input_uri, 11, 7)).to_s
    text.should contain("Array(Char)")
    text.should_not contain("zzheucristic")
    client.shutdown
  end
end
