require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

describe Heucristic::Server::UnreachableChecker do
  it "runs nothing when the option is off" do
    events = Channel(Heucristic::Index::Event).new(1)
    checker = Heucristic::Server::UnreachableChecker.new(events)
    checker.start("/nonexistent", "crystal", 1)

    select
    when events.receive then raise "expected no unreachable event"
    when timeout(200.milliseconds)
    end
  end
end

describe Heucristic::Server::Loop, "unreachable defs on save" do
  root = File.expand_path("../../fixtures/unreachable", __DIR__)
  path = File.join(root, "src", "main.cr")
  uri = "file://#{path}"

  it "reports every def nothing calls as an unnecessary hint from crystal" do
    client = LspClient.in_process
    client.initialize!(root, dead_code: true)
    client.await_notification(Notice::Indexed)
    client.open(uri, File.read(path))
    client.save(uri)

    diagnostics = client.await_diagnostics(uri, 60.seconds) do |found|
      found.any? { |entry| entry["source"].as_s == "crystal" }
    end
    dead = diagnostics.select { |entry| entry["source"].as_s == "crystal" }
    messages = dead.map(&.["message"].as_s).join("\n")
    messages.should contain("Thing#unused")
    messages.should contain("Thing#extra")
    dead[0]["severity"].as_i.should eq(4)
    dead[0]["tags"][0].as_i.should eq(1)
    client.shutdown
  end

  it "does not report a def that only a defined flag reaches" do
    client = LspClient.in_process
    client.initialize!(root, dead_code: true, defines: ["extra_check"])
    client.await_notification(Notice::Indexed)
    client.open(uri, File.read(path))
    client.save(uri)

    diagnostics = client.await_diagnostics(uri, 60.seconds) do |found|
      found.any? { |entry| entry["source"].as_s == "crystal" }
    end
    dead = diagnostics.select { |entry| entry["source"].as_s == "crystal" }
    messages = dead.map(&.["message"].as_s).join("\n")
    messages.should contain("Thing#unused")
    messages.should_not contain("Thing#extra")
    client.shutdown
  end

  it "clears a dead def's hint as soon as the file is saved again" do
    client = LspClient.in_process
    client.initialize!(root, dead_code: true)
    client.await_notification(Notice::Indexed)
    client.open(uri, File.read(path))
    client.save(uri)
    client.await_diagnostics(uri, 60.seconds) do |found|
      found.any? { |entry| entry["source"].as_s == "crystal" }
    end

    client.save(uri)
    cleared = client.await_diagnostics(uri) { true }
    cleared.any? { |entry| entry["source"].as_s == "crystal" }.should be_false
    client.shutdown
  end
end
