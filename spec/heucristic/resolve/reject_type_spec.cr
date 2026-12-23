require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  struct Number
  end

  struct Int32 < Number
  end

  module Enumerable(T)
    def reject(& : T ->) : Array(T)
    end

    def reject(type : U.class) : Array(T) forall U
    end

    def reject(pattern) : Array(T)
    end
  end

  class Array(T)
    include Enumerable(T)
  end

  class Animal
  end

  class Dog < Animal
  end
  CR

describe Heucristic::Resolve::Receiver, "Enumerable#reject with a type" do
  [
    SizedAs.new(%(d = [1, nil, "s"].reject(Nil); d.size), ["Array(Int32 | String)"]),
    SizedAs.new(%(d = [1, "s"].reject(Number); d.size), ["Array(String)"]),
    SizedAs.new(%(d = [1].reject(Int32); d.size), ["Array(NoReturn)"]),
    SizedAs.new(%(d = [Animal.new].reject(Dog); d.size), ["Array(Animal)"]),
    SizedAs.new(%(d = [[1], ["s"]].reject(Array(Int32)); d.size), ["Array(Array(String))"]),
    SizedAs.new(%(d = [1, nil].reject(1); d.size), ["Array(Int32 | Nil)"]),
    SizedAs.new(%(d = [1, nil].reject { |f| f }; d.size), ["Array(Int32 | Nil)"]),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end
