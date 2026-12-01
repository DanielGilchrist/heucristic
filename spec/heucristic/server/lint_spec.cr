require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

private def ameba_diagnostics(diagnostics : Array(JSON::Any)) : Array(JSON::Any)
  diagnostics.select { |diagnostic| diagnostic["source"]?.try(&.as_s) == "ameba" }
end

describe Heucristic::Server::Loop, "lint diagnostics" do
  root = File.expand_path("../../fixtures/lint", __DIR__)
  path = File.join(root, "src", "lint.cr")
  uri = "file://#{path}"
  fake_compiler = File.expand_path("../../support/fake_compiler", __DIR__)

  it "publishes the project's ameba issues as diagnostics from ameba" do
    client = LspClient.in_process
    client.initialize!(root, compiler: fake_compiler)
    client.await_notification(Notice::Indexed)
    client.open(uri, File.read(path))

    diagnostics = client.await_diagnostics(uri) { |found| !ameba_diagnostics(found).empty? }
    linted = ameba_diagnostics(diagnostics)
    linted.map(&.["code"].as_s).should eq(["Style/Thing", "Lint/Other"])
    linted.map(&.["severity"].as_i).should eq([2, 3])
    linted[0]["message"].as_s.should eq("Fix this thing")
    linted[0]["range"]["start"]["character"].as_i.should eq(6)
    linted[0]["range"]["end"]["character"].as_i.should eq(9)
    client.shutdown
  end

  it "runs ameba again on save so the diagnostics follow the file" do
    client = LspClient.in_process
    client.initialize!(root, compiler: fake_compiler)
    client.await_notification(Notice::Indexed)
    client.open(uri, File.read(path))
    client.await_diagnostics(uri) { |found| !ameba_diagnostics(found).empty? }

    ENV["HEUCRISTIC_AMEBA_RULE"] = "Style/Changed"
    begin
      client.save(uri)
      saved = client.await_diagnostics(uri) do |found|
        ameba_diagnostics(found).any? { |diagnostic| diagnostic["code"].as_s == "Style/Changed" }
      end
      ameba_diagnostics(saved).map(&.["code"].as_s).should contain("Style/Changed")
    ensure
      ENV.delete("HEUCRISTIC_AMEBA_RULE")
    end
    client.shutdown
  end

  it "runs nothing from ameba when the setting turns it off" do
    client = LspClient.in_process
    client.initialize!(root, compiler: fake_compiler, ameba: false)
    client.await_notification(Notice::Indexed)
    client.open(uri, File.read(path))
    client.hover(uri, 0, 0)

    first = client.await_diagnostics(uri) { true }
    ameba_diagnostics(first).should be_empty
    client.shutdown
  end
end
