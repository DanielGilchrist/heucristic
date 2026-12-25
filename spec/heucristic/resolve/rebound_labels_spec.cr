require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Stream(T)
    def initialize(@value : T)
    end

    def token(&) : Nil
      yield({k: :word, v: @value})
    end

    def tokens(&) : Nil
      yield [{k: :word, v: @value}]
    end
  end
  CR

describe Heucristic::Resolve::Unions, "a named tuple a method yields without a restriction" do
  {
    "Stream.new('a').token { |t| x = t; x.size }"     => "NamedTuple(k: Symbol, v: Char)",
    "Stream.new('a').token { |t| x = t[:v]; x.size }" => "Char",
    "Stream.new('a').tokens { |t| x = t; x.size }"    => "Array(NamedTuple(k: Symbol, v: Char))",
  }.each do |body, type|
    it "keeps its labels in `#{body}`" do
      top_level_receivers(PRELUDE, body).should eq([type])
    end
  end
end
