require "../../spec_helper"
require "../../support/receivers"

private HEAD = <<-CR
  enum Color
    Red
  end

  class Reel
    @at : Int64 = 0
    @maybe : Int64? = nil
    @color : Color = :red
    @both : Int32 | Int64 = 0
    @narrow : Int8 | Int16 = 0
    @@total : Int64 = 0

    def run : Nil
      x : Int64 = 0

  CR

describe Heucristic::Resolve::Receiver, "the value of assigning a literal" do
  {
    "@at = 0u64" => "Int64", "@maybe = 1" => "Int64", "@color = :red" => "Color",
    "@both = 1" => "Int32", "@both = 1_i64" => "Int64", "@@total = 1" => "Int64",
    "x = 1" => "Int64", "z = 1" => "Int32", "z = @at = 3" => "Int64",
  }.each do |assignment, type|
    it "is #{type} for `#{assignment}`, as crystal run prints" do
      source = "#{HEAD}      d = (#{assignment}); d.size\n    end\n  end\n"
      line = HEAD.lines.size + 1
      column = source.lines[line - 1].index!("d.size") + 3
      receiver_at(source, line, column).should eq(type)
    end
  end

  it "is unknown when several declared types take the literal (crystal run: Int16)" do
    source = "#{HEAD}      d = (@narrow = 1); d.size\n    end\n  end\n"
    line = HEAD.lines.size + 1
    column = source.lines[line - 1].index!("d.size") + 3
    receiver_at(source, line, column).should contain("converts to several")
  end
end
