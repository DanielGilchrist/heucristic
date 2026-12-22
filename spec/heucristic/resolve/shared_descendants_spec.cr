require "../../spec_helper"

private NARROWED = {
  {"a class to its subclasses that include a module", "Animal", "Named", "Cat | Dog"},
  {"a class whose subclass includes it through another module", "Plant", "Named", "Rose"},
  {"a module to the types that include both", "Named", "Marked", "Cat"},
  {"a module to the includers below a class", "Marked", "Pet", "Hound"},
  {"a class to a module nothing below it includes", "Animal", "Other", "NoReturn"},
  {"a class to an unrelated class", "Animal", "Alone", "NoReturn"},
  {"a union member by member", "Animal | Alone", "Named", "Cat | Dog"},
  {"a class that includes the module itself", "Cat", "Named", "Cat"},
  {"a class to an applied module nothing includes", "Plant", "Many(Int32)", "NoReturn"},
  {"a class to a generic module a subclass includes", "Stone", "Many", "Pebble"},
}

private SOURCE = <<-CR
  module Named
  end

  module Titled
    include Named
  end

  module Marked
  end

  module Other
  end

  module Many(T)
  end

  abstract class Animal
  end

  class Dog < Animal
    include Named
  end

  class Puppy < Dog
  end

  class Cat < Animal
    include Named
    include Marked
  end

  class Fish < Animal
  end

  class Plant
  end

  class Rose < Plant
    include Titled
  end

  class Pet
  end

  class Hound < Pet
    include Marked
  end

  class Stone
  end

  class Pebble < Stone
    include Many(Int32)
  end

  class Shelf
  end

  class Crate(T) < Shelf
    include Named
  end

  class Alone
  end

  class Desk
  end

  class Drawer < Desk
    include Missing
  end
  CR

private def narrowed(declared : String, target : String) : String
  source = "#{SOURCE}\ndef go(value : #{declared})\n  value.size if value.is_a?(#{target})\nend\n"
  receiver_of_size(source, "value.size")
end

describe Heucristic::Resolve::Narrowing do
  NARROWED.each do |(situation, declared, target, type)|
    it "narrows #{situation} as the compiler does: #{type}" do
      narrowed(declared, target).should eq(type)
    end
  end

  it "does not guess the arguments of a generic subclass that includes the module" do
    narrowed("Shelf", "Named").should eq(
      "unknown (ambiguous: a generic type is both Shelf and Named)"
    )
  end

  it "does not rule a module out when a subclass includes something unresolved" do
    narrowed("Desk", "Named").should start_with("unknown")
  end

  it "does not guess which includer applies a generic module to the given argument" do
    narrowed("Stone", "Many(String)").should eq(
      "unknown (ambiguous: a generic type is both Stone and Many(String))"
    )
  end
end
