require "../../spec_helper"

private def event(name : String) : LSProtocol::FileEvent
  LSProtocol::FileEvent.new(
    type: LSProtocol::FileChangeType::Changed, uri: URI.parse("file:///p/#{name}")
  )
end

private def names(events : Array(LSProtocol::FileEvent)) : Array(String)
  events.map(&.uri.path)
end

describe Heucristic::Server::WatchQueue do
  it "holds changes until the initial index is in, then hands them over in order" do
    queue = Heucristic::Server::WatchQueue.new
    queue.admit([event("a.cr")]).should be_empty
    queue.admit([event("b.cr"), event("a.cr")]).should be_empty
    names(queue.release).should eq(["/p/a.cr", "/p/b.cr", "/p/a.cr"])
  end

  it "passes changes straight through once released, and releases nothing twice" do
    queue = Heucristic::Server::WatchQueue.new
    queue.release
    names(queue.admit([event("c.cr")])).should eq(["/p/c.cr"])
    queue.release.should be_empty
  end
end
