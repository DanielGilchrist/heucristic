require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

describe Heucristic::Server::Loop, "formatting" do
  root = File.expand_path("../../fixtures/lint", __DIR__)
  path = File.join(root, "src", "lint.cr")
  uri = "file://#{path}"

  format_params = {
    "textDocument" => {"uri" => uri},
    "options"      => {"tabSize" => 2, "insertSpaces" => true},
  }

  it "returns one edit replacing the whole open buffer, not the file on disk" do
    client = LspClient.in_process
    client.initialize!(root, ameba: false)
    client.await_notification(Notice::Indexed)
    client.open(uri, "def  foo(x)\n  x+1\nend\n")

    response = client.request(:document_formatting, format_params)
    response.error.should be_nil
    edits = response.result.try(&.as_a)
    edits.try(&.size).should eq(1)
    edit = edits.try(&.first)
    edit.try(&.["newText"].as_s).should eq("def foo(x)\n  x + 1\nend\n")
    edit.try(&.["range"]["start"]["line"].as_i).should eq(0)
    edit.try(&.["range"]["start"]["character"].as_i).should eq(0)
    edit.try(&.["range"]["end"]["line"].as_i).should eq(3)
    edit.try(&.["range"]["end"]["character"].as_i).should eq(0)
    client.shutdown
  end

  it "returns no edits when the buffer is already formatted" do
    client = LspClient.in_process
    client.initialize!(root, ameba: false)
    client.await_notification(Notice::Indexed)
    client.open(uri, "def foo(x)\n  x + 1\nend\n")

    response = client.request(:document_formatting, format_params)
    response.error.should be_nil
    response.result.try(&.as_a.empty?).should be_true
    client.shutdown
  end

  it "returns no edits and no error when the buffer does not parse" do
    client = LspClient.in_process
    client.initialize!(root, ameba: false)
    client.await_notification(Notice::Indexed)
    client.open(uri, "def foo(\n")

    response = client.request(:document_formatting, format_params)
    response.error.should be_nil
    response.result.try(&.as_a.empty?).should be_true
    client.shutdown
  end
end
