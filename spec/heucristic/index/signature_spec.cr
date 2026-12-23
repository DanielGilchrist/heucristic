require "../../spec_helper"
require "../../../src/heucristic/index/signature"

private def listed(parameters : String) : String
  node = Heucristic::Syntax.parse("def f(#{parameters})\nend", "a.cr").as(Crystal::Def)
  Heucristic::Index::Signature.listed(Heucristic::Index::Signature.parameters(node))
end

describe Heucristic::Index::Signature do
  {
    "x, *, y : Int32", "*, y : Int32, z = 1", "x, *rest, y : Int32", "x, y", "x, *, y, **options",
    "**options", "x, *, y, &block",
  }.each do |parameters|
    it "lists `#{parameters}` as it is written" do
      listed(parameters).should eq(parameters)
    end
  end
end
