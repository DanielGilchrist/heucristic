require "../../spec_helper"

private URI_MARKUP = "file:///tmp/heucristic-spec/markup_kind.cr"

describe Heucristic::Server::Loop, "markup kind" do
  it "sends the markup kind LSP 3.17 defines" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty")
    client.await_notification(Heucristic::Server::Notice::Indexed)
    client.open(URI_MARKUP, "x = 1\n")
    client.await_diagnostics
    client.hover(URI_MARKUP, 0, 0).result.try(&.["contents"]["kind"]).should eq("markdown")
    client.shutdown
  end
end
