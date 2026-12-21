require "../../spec_helper"
require "./spec_helper"

describe Heucristic::Untyped::Inline do
  it "says what would type each call, once per chain" do
    UntypedFixture.inline(<<-CR).should eq([
      class Counter
        def initialize
          @count = Tally.size_of(1)
        end

        def label
          "c"
        end

        def run(tally : Tally) : Nil
          label.upcase.size
          @count.succ
          tally.measure
        end
      end
      CR
      {3, "Tally.size_of has no return type: add a shim in shims/"},
      {11, "Counter#label has no return type"},
      {12, "@count in Counter needs a declared type"},
      {13, "Tally#measure has no return type: add a shim in shims/"},
    ])
  end

  it "stays quiet about a stdlib instance variable, which the project cannot fix" do
    UntypedFixture.inline("def run(tally : Tally)\n  tally.total.succ\nend\n").should be_empty
  end
end
