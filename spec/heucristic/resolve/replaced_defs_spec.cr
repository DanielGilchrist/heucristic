require "../../spec_helper"
require "../../support/size_receivers"

describe Heucristic::Resolve::Methods, "a def that a later one replaces" do
  {
    {"a : String", "a : String, b = 2"}               => "Char",
    {"a : String", "x : String, b = 2"}               => "Char",
    {"a : String, b = 2", "a : String, b = 2, c = 3"} => "Char",
    {"a : String", "a : String, *b"}                  => "Int32",
    {"a : String, *b", "a : String, b = 2"}           => "Char",
    {"a : String", "a : Object, *, k = 1"}            => "Int32",
    {"a : Object, *, k = 1", "a : String"}            => "Char",
  }.each do |(earlier, later), type|
    it "types f(\"a\") with (#{earlier}) then (#{later}) (crystal run: #{type})" do
      prelude = <<-CR
        def f(#{earlier}) : Int32
        end

        def f(#{later}) : Char
        end
        CR
      size_receivers(prelude, "d = f(\"a\"); d.size").should eq([type])
    end
  end
end

describe Heucristic::Resolve::OverloadOrder, "#replaces?" do
  {
    {"a : String", "a : String, b = 2"}     => true,
    {"a : String, *b", "a : String, b = 2"} => false,
    {"a : String", "a : String, *b"}        => false,
  }.each do |(earlier, later), replaced|
    it "is #{replaced} for (#{later}) after (#{earlier}) (crystal run)" do
      source = "def f(#{earlier})\nend\ndef f(#{later})\nend\n"
      tree = Heucristic::Syntax.parse(source, "a.cr")
      raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

      text = Heucristic::Document::Text.new(source)
      index = Heucristic::Index::Collector.collect("a.cr", text, tree, SPEC_CRYSTAL)
      workspace = Heucristic::Index::Workspace.new
      workspace.update(index)
      order = Heucristic::Resolve::OverloadOrder.new(Heucristic::Resolve::Types.new(workspace))
      order.replaces?(index.defs[1], index.defs[0]).should eq(replaced)
    end
  end
end
