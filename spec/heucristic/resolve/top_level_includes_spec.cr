require "../../spec_helper"

private PRELUDE = <<-CR
  class Object
  end
  class Reference < Object
  end
  class String < Reference
  end
  struct Int32
  end
  module Helpers
    def shared : Int32
    end
  end
  class Other < Reference
    include Helpers
    def only_other : String
    end
  end
  include Helpers

  CR

describe Heucristic::Resolve::Methods, "a module included at the top level" do
  it "answers a bare call with its own methods (crystal run: Int32)" do
    top_level_receivers(PRELUDE, "found = shared\nfound.size").should eq(["Int32"])
  end

  it "never answers with a method of another type that includes it (crystal build: undefined)" do
    types = top_level_receivers(PRELUDE, "found = only_other\nfound.size")
    types.first.should start_with("unknown")
  end

  it "never answers a call inside a type that way either (crystal build: undefined)" do
    asking = <<-CR
      class Asking < Reference
        def ask
          found = only_other
          found.size
        end
      end
      CR
    top_level_receivers(PRELUDE, asking).first.should start_with("unknown")
  end
end
