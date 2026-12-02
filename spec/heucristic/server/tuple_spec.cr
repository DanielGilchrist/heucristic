require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

describe Heucristic::Server::Loop, "tuple literals" do
  uri = "file:///tmp/heucristic-spec/tuple.cr"
  source = <<-CR
    module Demo
      SEQUENCE = {'r', 'o', 'y'}
    end

    slice = Demo::SEQUENCE[1..]
    slice
    head = Demo::SEQUENCE[0...2]
    head
    backwards = Demo::SEQUENCE.reverse
    backwards
    CR

  it "types literal-range slices and reverse of a tuple constant" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty", stdlib: true)
    client.await_notification(Notice::Indexed, 60.seconds)
    client.open(uri, source)
    client.await_diagnostics

    hover_text(client.hover(uri, 5, 1)).to_s.should contain("Tuple(Char, Char)")
    hover_text(client.hover(uri, 7, 1)).to_s.should contain("Tuple(Char, Char)")
    hover_text(client.hover(uri, 9, 1)).to_s.should contain("Tuple(Char, Char, Char)")
    client.shutdown
  end
end
