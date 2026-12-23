require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  struct Int32
    def +(other : Float64) : Float64
    end

    def -(other : Float64) : Float64
    end

    def /(other : Int32) : Float64
    end

    def >(other : Int32) : Bool
    end

    def <(other : Int32) : Bool
    end

    def ==(other : Int32) : Bool
    end
  end

  struct Float64
    def *(other : Int32) : Float64
    end
  end

  class Array(T)
    def each(&) : Nil
      yield T.new
    end
  end

  def puts(*values : String) : Nil
  end

  def maybe(n : Int32) : Int32 | String | Nil
  end

  def flag(n : Int32) : Bool?
  end
  CR

describe Heucristic::Resolve::Receiver, "a value that is never falsey where it has to be" do
  [
    SizedAs.new(%(d = "s"; if d; else; d.size; end), ["String"]),
    SizedAs.new(%(d = "s"; return if d; d.size), ["String"]),
    SizedAs.new("d = maybe(n); return if d; d.size", ["Nil"]),
    SizedAs.new("d = flag(n); return if d; d.size", ["Bool | Nil"]),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end
