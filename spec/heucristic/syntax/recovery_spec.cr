require "../../spec_helper"

describe Heucristic::Syntax, "recover" do
  it "returns the tree as-is when the source already parses" do
    Heucristic::Syntax.recover("x = 1\n", "x.cr").is_a?(Crystal::ASTNode).should be_true
  end

  it "closes a missing end and says what it repaired" do
    recovered = Heucristic::Syntax.recover("def run\n  1\n", "x.cr")
    recovered.is_a?(Heucristic::Syntax::Recovered).should be_true
    if recovered.is_a?(Heucristic::Syntax::Recovered)
      recovered.repairs.should eq(["closed a block with `end`"])
      recovered.error.message.should contain("expecting identifier 'end'")
    end
  end

  it "keeps the locations of code before the repair" do
    recovered = Heucristic::Syntax.recover("name = \"abc\"\ndef run\n  name\n", "x.cr")
    if recovered.is_a?(Heucristic::Syntax::Recovered)
      recovered.tree.location.try(&.line_number).should eq(1)
    else
      recovered.should be_a(Heucristic::Syntax::Recovered)
    end
  end

  it "gives up on source it cannot repair within its limits" do
    deep = ("def run\n" * 40) + "1\n"
    Heucristic::Syntax.recover(deep, "x.cr").is_a?(Heucristic::Syntax::Broken).should be_true
  end
end
