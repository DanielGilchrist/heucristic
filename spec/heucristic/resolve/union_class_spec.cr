require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Object
  end

  struct Value < Object
  end

  struct Int32 < Value
  end

  struct Int64 < Value
  end

  class Class < Value
    def name : String
    end

    def |(other : U.class) forall U
    end
  end

  struct Union
    def self.parse(text : String) : self
    end
  end

  class Reader
    def read(type : Int32.class) : Char
    end

    def read(type : T.class) : T forall T
    end
  end

  alias Whole = Int32 | Int64

  def plain(type : Int32.class) : Char
  end

  def plain(type) : String
  end

  def both(type : (Int32 | Int64).class) : Char
  end

  def both(type) : String
  end

  def unwrapped(type : T?.class) : T forall T
  end

  CR

describe Heucristic::Resolve::Receiver, "a union written as a value" do
  {
    "(Int32 | Int64)"                => "(Int32 | Int64).class",
    "(Int32 | Int32)"                => "Int32.class",
    "Whole"                          => "(Int32 | Int64).class",
    "(q ? Int32 : Int64)"            => "Int32.class | Int64.class",
    "(Int32 | Int64).name"           => "String",
    "Whole.parse(\"1\")"             => "Int32 | Int64",
    "Reader.new.read(Int32 | Int64)" => "Int32 | Int64",
    "plain(Int32 | Int64)"           => "String",
    "plain(q ? Int32 : Int64)"       => "Char | String",
    "both(Int32 | Int64)"            => "Char",
    "both(Int32)"                    => "Char",
    "both(q ? Int32 : Int64)"        => "Char",
    "both(Int32 | Int64 | Nil)"      => "String",
    "unwrapped(Int32 | Nil)"         => "Int32",
  }.each do |expression, type|
    it "types `#{expression}` as #{type} (crystal run)" do
      size_receivers(PRELUDE, "found = #{expression}\n  found.size").should eq([type])
    end
  end
end
