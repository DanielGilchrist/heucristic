require "../../spec_helper"

describe Heucristic::Server::Options do
  it "reads the index worker count, refusing anything but a positive integer" do
    Heucristic::Server::Options.workers(nil).should eq(Heucristic::Index::Loader::DEFAULT_WORKERS)
    Heucristic::Server::Options.workers(JSON.parse(%({"indexWorkers": 6}))).should eq(6)
    Heucristic::Server::Options.workers(JSON.parse(%({"indexWorkers": 0})))
      .should eq(Heucristic::Server::InvalidWorkers.new("0"))
    Heucristic::Server::Options.workers(JSON.parse(%({"indexWorkers": "lots"})))
      .should eq(Heucristic::Server::InvalidWorkers.new(%("lots")))
  end
end
