require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

private def ameba_diagnostics(diagnostics : Array(JSON::Any)) : Array(JSON::Any)
  diagnostics.select { |diagnostic| diagnostic["source"]?.try(&.as_s) == "ameba" }
end

describe Heucristic::Server::Loop, "ameba code actions" do
  root = File.expand_path("../../fixtures/lint", __DIR__)
  path = File.join(root, "src", "lint.cr")
  uri = "file://#{path}"
  fake_compiler = File.expand_path("../../support/fake_compiler", __DIR__)

  code_action_params = {
    "textDocument" => {"uri" => uri},
    "range"        => {
      "start" => {"line" => 0, "character" => 0},
      "end"   => {"line" => 0, "character" => 0},
    },
    "context" => {"diagnostics" => Array(String).new},
  }

  it "offers one fix-all action that applies ameba's fix to the unsaved buffer" do
    client = LspClient.in_process
    client.initialize!(root, compiler: fake_compiler)
    client.await_notification(Notice::Indexed)
    client.open(uri, "class Buffer\nend\n")
    client.await_diagnostics(uri) { |found| !ameba_diagnostics(found).empty? }

    response = client.request(:code_action, code_action_params)
    response.error.should be_nil
    actions = response.result.try(&.as_a) || Array(JSON::Any).new
    actions.size.should eq(1)
    action = actions[0]
    action["title"].as_s.should eq("Fix ameba issues in this file")
    action["kind"].as_s.should eq("quickfix")
    edits = action["edit"]["changes"].as_h.values.first.as_a
    edits.size.should eq(1)
    edits[0]["newText"].as_s.should eq("class Fixed\nend\n")
    edits[0]["range"]["end"]["line"].as_i.should eq(2)
    File.read(path).should eq("class Lint\nend\n")
    client.shutdown
  end

  it "offers nothing when ameba is turned off" do
    client = LspClient.in_process
    client.initialize!(root, compiler: fake_compiler, ameba: false)
    client.await_notification(Notice::Indexed)
    client.open(uri, File.read(path))

    response = client.request(:code_action, code_action_params)
    response.error.should be_nil
    response.result.try(&.as_a.empty?).should be_true
    client.shutdown
  end
end
