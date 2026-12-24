require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  struct Int32
  end
  class String
  end
  class Options
    def self.new(options : Options)
      options.is_a?(self) ? options : super
    end
    def self.new(size : Int32? = nil)
      new(width: size || 1)
    end
    def initialize(*, @width : Int32)
    end
  end
  class Loose
    def self.new(size : Int32)
      new(name: "a")
    end
    def self.new(*, name : String)
      name
    end
  end
  class Hops
    def self.new(size : Int32)
      new("a")
    end
    def self.new(name : String)
      new(wide: true)
    end
    def self.new(*, wide : Bool)
      1
    end
  end
  class Splatted
    def self.new(size : Int32)
      new(*{"a", 1})
    end
    def self.new(a : String, b : Int32)
      'c'
    end
  end
  CR

describe Heucristic::Resolve::Receiver, "a self.new that ends in new" do
  {"Options.new", "Options.new(1)"}.each do |call|
    it "types `#{call}` by the constructors its body can reach (crystal run: Options)" do
      size_receivers(PRELUDE, "d = #{call}; d.size").should eq(["Options"])
    end
  end

  {
    "Loose.new(1)"    => "String",
    "Hops.new(1)"     => "Int32",
    "Splatted.new(1)" => "Char",
  }.each do |call, type|
    it "is unknown for `#{call}`, which builds something else (crystal run: #{type})" do
      size_receivers(PRELUDE, "d = #{call}; d.size").first.should start_with("unknown")
    end
  end
end
