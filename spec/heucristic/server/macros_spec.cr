require "../../spec_helper"

describe Heucristic::Server::Macros do
  it "gives the helper the project's own lib folder, not one relative to a resolved link" do
    events = Channel(Heucristic::Index::Event).new
    root = File.expand_path("../../fixtures/macros", __DIR__)
    helper = File.expand_path("../../support/paths_semantic", __DIR__)
    Heucristic::Server::Macros.new(events).start(root, helper, :main)

    events.receive.should be_a(Heucristic::Index::MacrosStarted)
    expanded = events.receive
    case expanded
    when Heucristic::Index::MacrosExpanded
      expanded.files.first.should eq(File.join(root, "lib"))
    else fail "expected an expansion, got #{expanded.class}"
    end
  end
end
