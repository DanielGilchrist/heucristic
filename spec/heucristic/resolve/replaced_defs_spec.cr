require "../../spec_helper"
require "../../support/size_receivers"

describe Heucristic::Resolve::Methods, "a def that a later one replaces" do
  {
    {"a : String", "a : String, b = 2"}               => "Char",
    {"a : String", "x : String, b = 2"}               => "Char",
    {"a : String, b = 2", "a : String, b = 2, c = 3"} => "Char",
    {"a : String", "a : String, *b"}                  => "Int32",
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
