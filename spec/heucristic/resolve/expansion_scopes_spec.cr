require "../../spec_helper"

private APART = {
  "struct Made\n  getter value : String\nend",
  "class Made\n  getter value = 'c'\nend",
  "def made\n  value = 'c'\nend",
}

private SHARED = {
  "value = 'c'",
  "struct Made\n  value = 'c'\nend",
  "module Made\n  value = 'c'\nend",
}

private SOURCE = <<-CR
  macro declare(name)
  end

  value = 1
  declare Made
  value.size
  CR

private def typed(expansion : String) : String
  expansions = [expansion_at(SOURCE, "declare Made", "declare", expansion)]
  receiver_of_size(SOURCE, "value.size", expansions)
end

describe Heucristic::Syntax::ExpansionLocals do
  APART.each do |expansion|
    it "keeps `#{expansion.lines[0]}; #{expansion.lines[1]}` out of the caller's locals" do
      typed(expansion).should eq("Int32")
    end
  end

  SHARED.each do |expansion|
    it "sees that `#{expansion.lines.join("; ")}` assigns the caller's local" do
      typed(expansion).should contain("assigned by the expansion of `declare`")
    end
  end

  it "reads the caller's local after an accessor of the same name in the expansion" do
    source = "macro declare(name)\nend\n\nvalue = 1\nmade = declare(1)\nmade.size"
    expansion = expansion_at(source, "declare(1)", "declare", "getter value = 'c'\nvalue")
    receiver_of_size(source, "made.size", [expansion]).should eq("Int32")
  end
end
