require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Animal
  end

  class Dog < Animal
  end

  class Cat < Animal
    def self.purr : Int32
    end

    def purr : Int32
    end
  end

  class Kitten < Cat
  end

  class Fox < Animal
    def purr : Int32
    end
  end

  module Loud
  end

  class Bell
    include Loud

    def purr : Int32
    end
  end

  class Drum
    include Loud
  end

  class Bag(T) < Drum
    def rustle : T
    end
  end

  def animal : Animal
  end

  def kind : Animal.class
  end

  def loud : Loud
  end

  def drum : Drum
  end
  CR

describe Heucristic::Resolve::Receiver, "a variable tested with responds_to?" do
  [
    SizedAs.new(
      "d = animal; if d.responds_to?(:purr); d.size; else; d.size; end",
      ["Cat | Fox", "Animal"]
    ),
    SizedAs.new(
      "d = kind; if d.responds_to?(:purr); d.size; else; d.size; end",
      ["Cat.class", "Animal.class"]
    ),
    SizedAs.new(
      "d = loud; if d.responds_to?(:purr); d.size; else; d.size; end",
      ["Bell", "Loud"]
    ),
    SizedAs.new("d = animal; if d.responds_to?(:missing); d.size; end", ["NoReturn"]),
    SizedAs.new(
      "if (d = animal).responds_to?(:purr); d.size; else; d.size; end; d.size",
      ["Cat | Fox", "Animal", "Animal"]
    ),
    SizedAs.new("e = 1; if (d = animal).responds_to?(:purr); e.size; end", ["Int32"]),
    SizedAs.new("e = 1; if (d = (e = 'c')).responds_to?(:ord); e.size; end", ["Char"]),
    SizedAs.new("e = 1; if [e = 'c'].is_a?(Array); e.size; end", ["Char"]),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end

  it "is unknown when a generic type below has the method" do
    size_receivers(PRELUDE, "d = drum; if d.responds_to?(:rustle); d.size; end").should eq(
      ["unknown (ambiguous: a generic type below Drum has `rustle`)"]
    )
  end
end
