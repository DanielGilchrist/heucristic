require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  def driver : Int32
  end

  def shared : Int32
  end

  abstract class Remote
    def own : Bool
    end
  end

  class Chrome < Remote
    def driver : String
    end

    def own : String
    end

    def partial : String
    end
  end

  class Firefox < Remote
    def driver : Char
    end
  end

  class Plain
  end

  class Fancy < Plain
    def driver : String
    end
  end
  CR

describe Heucristic::Resolve::Receiver, "a call on self that only subclasses answer" do
  {
    {"abstract class Remote", "driver", "Char | String"},
    {"abstract class Remote", "shared", "Int32"},
    {"abstract class Remote", "own", "Bool | String"},
    {"class Chrome", "driver", "String"},
    {"class Plain", "driver", "Int32 | String"},
  }.each do |opening, name, type|
    it "types `#{name}` in `#{opening}` as #{type}" do
      body = "#{opening}\n  def go : Nil\n    value = #{name}\n    value.size\n  end\nend"
      top_level_receivers(PRELUDE, body).should eq([type])
    end
  end

  it "does not type one that only some subclasses answer" do
    body = "abstract class Remote\n  def go : Nil\n    value = partial\n    value.size\n  end\nend"
    top_level_receivers(PRELUDE, body).first.should contain("unknown")
  end
end
