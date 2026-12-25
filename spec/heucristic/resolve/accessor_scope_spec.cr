require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Counting
  end

  class Recording
  end
  CR

describe Heucristic::Resolve::Receiver, "an accessor's block" do
  {
    "class Shelf\n  getter made : Counting = Counting.new\n" \
    "  getter other : Nil do\n    made.size\n    nil\n  end\nend" => "Counting",
    "class Shelf\n  getter made = Counting.new\n" \
    "  getter other : Nil do\n    made.size\n    nil\n  end\nend" => "Counting",
    "made = Recording.new\nclass Shelf\n  getter made = Counting.new\n" \
    "  getter other : Nil do\n    made.size\n    nil\n  end\nend" => "Counting",
    "made = Recording.new\nclass Shelf\n  getter other : Nil do\n" \
    "    made = Counting.new\n    made.size\n    nil\n  end\nend" => "Counting",
    "made = Recording.new\nclass Shelf\n  getter other : Nil do\n" \
    "    made = Counting.new\n    nil\n  end\nend\nmade.size" => "Recording",
    "made : Recording = Recording.new\nclass Shelf\n" \
    "  getter other : Nil do\n    made = Counting.new\n" \
    "    made.size\n    nil\n  end\nend" => "Counting",
    "made = Recording.new\nclass Shelf\n" \
    "  getter other : Nil do\n    swap = -> { made = Counting.new }\n" \
    "    swap.call\n    nil\n  end\nend\nmade.size" => "Recording",
    "def getter(name)\nend\n\n" \
    "def go\n  made = Recording.new\n  getter(made.size)\nend" => "Recording",
    "made : Int64 = 1_i64\nclass Shelf\n" \
    "  getter other : Nil do\n    made = 5\n    made.size\n    nil\n  end\nend" => "Int32",
    "made = Recording.new\nswap = -> { made }\nclass Shelf\n" \
    "  getter other : Nil do\n    made = Counting.new\n    nil\n  end\nend\n" \
    "made.size" => "Recording",
  }.each do |body, type|
    it "is a scope of its own in `#{body}` (crystal run: #{type})" do
      top_level_receivers(PRELUDE, body).should eq([type])
    end
  end

  it "is not searched for where a local of the file is first assigned" do
    source = "class Shelf\n  getter(other : Nil) { made = 1; nil }\nend\nmade = 2"
    tree = Heucristic::Syntax.parse(source, "a.cr").as(Crystal::ASTNode)
    found = Heucristic::Resolve::LocalAssignments.first_target(tree, "made")
    found.try(&.location).try(&.line_number).should eq(4)
  end
end
