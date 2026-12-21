require "../../spec_helper"
require "file_utils"

private alias Notice = Heucristic::Server::Notice

private def write_clock(path : String, returned : String) : Nil
  File.write(path, "class Clock\n  def now : #{returned}\n  end\nend\n")
end

private def watched(client : LspClient, path : String, type : Int32) : Nil
  client.notify(:did_change_watched_files, {
    "changes" => [{"uri" => "file://#{path}", "type" => type}],
  })
end

describe Heucristic::Server::Loop, "files changed outside the editor" do
  it "registers a watcher and re-indexes a changed or deleted file the editor does not have open" do
    root = File.join(Dir.tempdir, "heucristic-spec-watched-#{Process.pid}")
    clock = File.join(root, "src", "clock.cr")
    Dir.mkdir_p(File.dirname(clock))
    begin
      write_clock(clock, "Int32")
      client = LspClient.in_process
      client.initialize!(root, watch_files: true)
      client.await_notification(Notice::Indexed)

      registration = client.await_request
      registration.method.should eq("client/registerCapability")
      options = registration.params.try(&.["registrations"][0]["registerOptions"])
      options.try(&.["watchers"][0]["globPattern"].as_s).should eq("**/*.cr")

      uri = "file://#{root}/src/main.cr"
      client.open(uri, "def run(clock : Clock)\n  clock.now\nend\n")
      client.await_diagnostics
      hover_text(client.hover(uri, 1, 9)).to_s.should contain("Int32")

      write_clock(clock, "String")
      watched(client, clock, 2)
      hover_text(client.hover(uri, 1, 9)).to_s.should contain("String")

      File.delete(clock)
      watched(client, clock, 3)
      hover_text(client.hover(uri, 1, 9)).to_s.should_not contain("String")
      client.shutdown
    ensure
      FileUtils.rm_rf(root)
    end
  end

  it "keeps a change reported before the initial index finishes" do
    root = File.join(Dir.tempdir, "heucristic-spec-watched-early-#{Process.pid}")
    clock = File.join(root, "src", "clock.cr")
    Dir.mkdir_p(File.dirname(clock))
    begin
      write_clock(clock, "Int32")
      client = LspClient.in_process
      client.initialize!(root, stdlib: true, watch_files: true)
      write_clock(clock, "String")
      watched(client, clock, 2)
      client.await_notification(Notice::Indexed, 60.seconds)

      uri = "file://#{root}/src/main.cr"
      client.open(uri, "def run(clock : Clock)\n  clock.now\nend\n")
      client.await_diagnostics
      hover_text(client.hover(uri, 1, 9)).to_s.should contain("String")
      client.shutdown
    ensure
      FileUtils.rm_rf(root)
    end
  end

  it "ignores a shard's spec file changed on disk" do
    root = File.join(Dir.tempdir, "heucristic-spec-watched-shard-spec-#{Process.pid}")
    clock = File.join(root, "src", "clock.cr")
    helper = File.join(root, "lib", "timer", "spec", "clock_helper.cr")
    Dir.mkdir_p(File.dirname(clock))
    Dir.mkdir_p(File.dirname(helper))
    begin
      write_clock(clock, "Int32")
      client = LspClient.in_process
      client.initialize!(root, watch_files: true)
      client.await_notification(Notice::Indexed)

      uri = "file://#{root}/src/main.cr"
      client.open(uri, "def run(clock : Clock)\n  clock.now\nend\n")
      client.await_diagnostics

      write_clock(helper, "String")
      watched(client, helper, 1)
      hover_text(client.hover(uri, 1, 9)).to_s.should_not contain("String")
      client.shutdown
    ensure
      FileUtils.rm_rf(root)
    end
  end
end
