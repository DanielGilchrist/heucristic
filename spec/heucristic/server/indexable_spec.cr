require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

describe Heucristic::Server::Loop, "indexable lookups" do
  uri = "file:///tmp/heucristic-spec/indexable.cr"
  source = <<-CR
    grid = [[1, 2], [3]]
    maybe = grid.dig?(0, 1)
    maybe
    direct = grid.dig(1, 0)
    direct
    lookup = [1, 2].fetch(5) { "none" }
    lookup
    found = [1, 2].find(offset: 0) { |x| x > 1 }
    found
    named = [1, 2].find("none", offset: 0) { |x| x > 1 }
    named
    same = [1, 2].equals?([1, 2]) { |a, b| a == b }
    same
    CR

  it "types dig, dig?, fetch, find and equals? through the shims" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty", stdlib: true)
    client.await_notification(Notice::Indexed, 60.seconds)
    client.open(uri, source)
    client.await_diagnostics

    hover_text(client.hover(uri, 2, 1)).to_s.should contain("Int32 | Nil")
    hover_text(client.hover(uri, 4, 1)).to_s.should contain("Int32")
    hover_text(client.hover(uri, 6, 1)).to_s.should contain("Int32 | String")
    hover_text(client.hover(uri, 8, 0)).to_s.should contain("Int32 | Nil")
    hover_text(client.hover(uri, 10, 0)).to_s.should contain("Int32 | String")
    hover_text(client.hover(uri, 12, 0)).to_s.should contain("Bool")
    client.shutdown
  end
end
