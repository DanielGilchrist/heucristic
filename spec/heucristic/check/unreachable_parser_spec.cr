require "../../spec_helper"

describe Heucristic::Check::UnreachableParser do
  it "reads each unreachable def from the compiler's tab separated output" do
    outcome = Heucristic::Check::UnreachableParser.parse("src/dead.cr:6:3\tThing#unused\t3 lines\n")
    outcome.is_a?(Heucristic::Check::UnreachableFindings).should be_true
    if outcome.is_a?(Heucristic::Check::UnreachableFindings)
      finding = outcome.findings.first
      finding.path.should eq("src/dead.cr")
      finding.line.should eq(6)
      finding.column.should eq(3)
      finding.name.should eq("Thing#unused")
      finding.lines.should eq(3)
    end
  end

  it "fails on output it does not recognise" do
    outcome = Heucristic::Check::UnreachableParser.parse("something unexpected\n")
    outcome.is_a?(Heucristic::Check::UnreachableFailed).should be_true
  end
end
