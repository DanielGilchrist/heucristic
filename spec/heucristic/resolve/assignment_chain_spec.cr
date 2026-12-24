require "../../spec_helper"
require "../../support/allocation"
require "../../support/receivers"

private def chain(assignments : Int32) : String
  steps = "if ARGV.empty?\n  pos += 1\nend\npos += 1\n" * assignments
  "struct Count\n  def +(other) : Count\n  end\nend\npos = Count.new\n#{steps}pos"
end

private def typing(assignments : Int32) : Int32
  source = chain(assignments)
  allocations { receiver_at(source, source.lines.size, 1).should eq("Count") }
end

describe Heucristic::Resolve::Receiver do
  it "types a long chain of assignments that each read the variable in steady work" do
    typing(24).should be < typing(12) * 4
  end
end
