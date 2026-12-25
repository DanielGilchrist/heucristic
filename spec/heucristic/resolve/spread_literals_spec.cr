require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  module Enumerable(T)
  end

  class Array(T)
    include Enumerable(T)

    def each(& : T ->) : Nil
    end
  end

  class Hash(K, V)
    include Enumerable({K, V})
  end

  def flag : Bool
  end

  def maybe : Int32?
  end

  pair = {1, "a"}
  list = [1]
  either = flag ? list : {'c', nil}
  CR

private def typed(value : String) : String
  top_level_receivers(PRELUDE, "result = #{value}\nresult.size").first
end

describe Heucristic::Resolve::Receiver, "a splat in a literal and a loop's value" do
  {
    "[*pair, 'c']"                                        => "Array(Int32 | String | Char)",
    "[*pair]"                                             => "Array(Int32 | String)",
    "[*list, 'c']"                                        => "Array(Int32 | Char)",
    %q([*{"a" => 1}])                                     => "Array(Tuple(String, Int32))",
    "[*either]"                                           => "Array(Int32 | Char | Nil)",
    "{*pair, *{'c'}}"                                     => "Tuple(Int32, String, Char)",
    "(while true; break 1; end)"                          => "Int32",
    "(while flag; break 1; end)"                          => "Int32 | Nil",
    "(while flag; 1; end)"                                => "Nil",
    "(until flag; break 'c' if flag; break 1; end)"       => "Char | Int32 | Nil",
    "(until false; break 1; end)"                         => "Int32 | Nil",
    "(while true; break; end)"                            => "Nil",
    "(while true; list.each { break 'c' }; break 1; end)" => "Int32",
    "(while found = maybe; break found; end)"             => "Int32 | Nil",
    "(while true; if flag; x = 'c'; break x; end; end)"   => "Char",
  }.each do |value, type|
    it "types `#{value}` as #{type} (crystal run)" do
      typed(value).should eq(type)
    end
  end

  [
    "[*missing]",
    "{*missing, 1}",
    "{*list}",
    "[*1]",
    "(while flag; break missing; end)",
  ].each do |value|
    it "gives `#{value}` no type" do
      typed(value).should start_with("unknown (")
    end
  end
end
