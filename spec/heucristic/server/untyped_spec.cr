require "../../spec_helper"
require "file_utils"

private alias Notice = Heucristic::Server::Notice

private SOURCE = <<-CR
  class Counter
    def initialize(size : Int32) : Nil
      @total = size.itself.fdiv(2)
    end

    def label
      "count"
    end

    def run : Int32
      label.upcase.size
      @total.to_s
      1
    end
  end
  CR

private alias Warning = {Int32, Int32, String}

private def warnings(root : String, folder : String, untyped : Bool?) : Array(Warning)
  Dir.mkdir_p(File.join(root, folder))
  path = File.join(root, folder, "counter.cr")
  File.write(path, SOURCE)
  client = LspClient.in_process
  client.initialize!(root, untyped: untyped)
  client.await_notification(Notice::Indexed)
  uri = "file://#{path}"
  marked = SOURCE + "\nreturn 1\n"
  client.open(uri, marked)
  published = client.await_diagnostics(uri) do |diagnostics|
    diagnostics.any? { |diagnostic| diagnostic["code"]? == "misplaced-control" }
  end
  client.shutdown
  published.select { |diagnostic| diagnostic["code"]? == "untyped" }.map do |diagnostic|
    start = diagnostic["range"]["start"]
    {start["line"].as_i, start["character"].as_i, diagnostic["message"].as_s}
  end
end

private def in_project(& : String -> Nil) : Nil
  root = File.join(Dir.tempdir, "heucristic-spec-untyped-#{Process.pid}")
  Dir.mkdir_p(root)
  yield root
ensure
  FileUtils.rm_rf(root) if root
end

describe Heucristic::Server::Loop, "untyped warnings" do
  it "marks the call that lost the type, not the rest of its chain" do
    in_project do |root|
      warnings(root, "src", true).should eq([
        {10, 4, "Counter#label has no return type"},
        {11, 11, "@total in Counter needs a declared type"},
      ])
    end
  end

  it "is off unless asked for" do
    in_project do |root|
      warnings(root, "src", nil).should be_empty
      warnings(root, "src", false).should be_empty
    end
  end

  it "leaves files outside src/ alone, as the command does" do
    in_project do |root|
      warnings(root, "spec", true).should be_empty
    end
  end
end
