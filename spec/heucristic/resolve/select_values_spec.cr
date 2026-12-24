require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Pipe(T)
    def receive : T
    end
  end

  class Job
  end

  class Stop
  end

  class Hub
    getter held : Pipe(Job) = Pipe(Job).new
    getter stop : Pipe(Stop) = Pipe(Stop).new
  end
  CR

private HUB = "hub = Hub.new\n"

describe Heucristic::Resolve::Receiver, "a value received in a select" do
  [
    SizedAs.new("select\nwhen held = hub.held.receive\n  held.size\nend", ["Job"]),
    SizedAs.new("d = select\nwhen held = hub.held.receive\n  held\nend\nd.size", ["Job"]),
    SizedAs.new(
      "select\nwhen d = hub.held.receive\nwhen d = hub.stop.receive\nend\nd.size", ["Job | Stop"]
    ),
    SizedAs.new(
      "select\nwhen d = hub.held.receive\nelse\n  d = 1\nend\nd.size", ["Int32 | Job"]
    ),
    SizedAs.new(
      "d = 1\nselect\nwhen d = hub.held.receive\nwhen hub.stop.receive\n  return\nend\nd.size",
      ["Job"]
    ),
    SizedAs.new(
      "d = 1\nselect\nwhen hub.held.receive\n  d = 'a'\nwhen hub.stop.receive\nend\nd.size",
      ["Char | Int32"]
    ),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, HUB + row.body).should eq(row.types)
    end
  end
end
