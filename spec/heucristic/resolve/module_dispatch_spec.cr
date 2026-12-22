require "../../spec_helper"

private MODULE_CALLS = {
  {"defs its includers override", "shape.sides", "String | Nil | Char"},
  {"a def no includer overrides", "shape.plain", "Bool"},
  {"self", "shape.me", "Leaf | Ringed"},
  {"the class of each includer", "shape.class", "Deep.class | Leaf.class | Ringed.class"},
  {"a def of a module that extends itself", "both.sides", "Int32 | Bool"},
  {"a def of a generic module", "many.count", "Int32"},
  {"a call on a module that only extends itself", "Lonely.sides", "Int32"},
}

private CLASS_CALLS = {
  {"subclasses sharing an override that returns self", "stream.flush", "Nil | Buffered | Direct"},
  {"an override shared by subclasses once", "stream.name", "Char | String"},
}

private CLASSES = <<-CR
  class Stream
    def flush : Nil
    end

    def name : Char
      'c'
    end
  end

  module Flushing
    def flush : self
      self
    end
  end

  class Buffered < Stream
    include Flushing

    def name : String
      "b"
    end
  end

  class Wrapped < Buffered
  end

  class Direct < Stream
    include Flushing
  end

  class Run
    def go(stream : Stream) : Nil
      stream.flush.size
      stream.name.size
    end
  end
  CR

private SOURCE = <<-CR
  class Object
    def class
    end
  end

  module Shape
    def sides : Int32
      1
    end

    def plain : Bool
      true
    end

    def me : self
      self
    end

    def partial : Int32
      1
    end
  end

  module Inner
    include Shape

    def sides : Char
      'c'
    end
  end

  abstract class Base
    include Shape

    def sides : Nil
    end
  end

  class Leaf < Base
  end

  class Deep < Leaf
    def sides : String
      "s"
    end
  end

  class Ringed
    include Inner
  end

  module Lonely
    extend self

    def sides : Int32
      2
    end
  end

  module Both
    extend self

    def sides : Int32
      2
    end
  end

  class Mixed
    include Both

    def sides : Bool
      true
    end
  end

  module Many(T)
    def count : Int32
      1
    end
  end

  class Pile(T)
    include Many(T)

    def count : T
    end
  end

  module Loose
    def bare
    end

    def widened : Int32
      1
    end
  end

  class Untyped
    include Loose

    def bare
    end

    def widened
    end
  end

  class Run
    def go(shape : Shape, both : Both, many : Many, loose : Loose) : Nil
      many.count.size
      loose.bare.size
      loose.widened.size
      shape.sides.size
      shape.plain.size
      shape.me.size
      shape.class.size
      both.sides.size
      Lonely.sides.size
    end
  end
  CR

describe Heucristic::Resolve::Dispatch do
  {
    {"the module's def when nothing states a type", "loose.bare", "Loose#bare"},
    {"an override that states no type", "loose.widened", "Untyped#widened"},
  }.each do |situation, call, culprit|
    it "blames #{situation}" do
      receiver_of_size(SOURCE, "#{call}.size").should eq(
        "unknown (no annotation: #{culprit} has no return type restriction)"
      )
    end
  end

  CLASS_CALLS.each do |(situation, call, type)|
    it "types #{situation} on a class as the compiler does: #{type}" do
      receiver_of_size(CLASSES, "#{call}.size").should eq(type)
    end
  end

  MODULE_CALLS.each do |(situation, call, type)|
    it "types #{situation} on a module as the compiler does: #{type}" do
      receiver_of_size(SOURCE, "#{call}.size").should eq(type)
    end
  end
end
