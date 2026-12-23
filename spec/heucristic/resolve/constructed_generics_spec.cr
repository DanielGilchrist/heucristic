require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  class Array(T)
    def map(& : T -> U) : Array(U) forall U
    end
  end

  class Crate(T)
    def initialize(@value : T)
    end

    def value : T
      @value
    end
  end

  class Pair(A, B)
    include Enumerable(A)

    def initialize(@a : Array(A), *, @b : B)
    end

    def initialize(@a : Array(A), @count : Int32, @b : B)
    end

    def second : B
      @b
    end

    def items : Array(A)
      @a
    end

    def each_item(& : A ->) : Nil
    end
  end

  class Opt(T)
    def initialize(@value : T? = nil)
    end

    def value : T?
      @value
    end
  end

  class Lazy(T)
    def initialize(&@block : -> T)
    end

    def get : T
      @block.call
    end
  end

  class Free(T)
    def initialize(@count : Int32)
    end

    def get : T
    end

    def all : Array(T)
    end
  end

  class Under(T) < Crate(T)
  end
  CR

describe Heucristic::Resolve::Receiver, "a generic type built from its arguments" do
  [
    SizedAs.new("d = Crate.new(1); d.size; d.value.size", ["Crate(Int32)", "Int32"]),
    SizedAs.new("d = Crate.new(q); d.value.size", ["Int32 | Nil"]),
    SizedAs.new("d = Crate.new(Crate.new('c')); d.value.value.size", ["Char"]),
    SizedAs.new(
      %(d = Pair.new([1], b: "s"); d.size; d.second.size),
      ["Pair(Int32, String)", "String"]
    ),
    SizedAs.new(%(d = Pair.new([1], 2, "s"); d.items.size), ["Array(Int32)"]),
    SizedAs.new(%(Pair.new([1], 2, "s").each_item { |d| d.size }), ["Int32"]),
    SizedAs.new("d = Opt.new(1); d.value.size", ["Int32 | Nil"]),
    SizedAs.new("d = Opt.new(q); d.size", ["Opt(Int32)"]),
    SizedAs.new("d = Lazy.new { 1.5 }; d.get.size", ["Float64"]),
    SizedAs.new("d = Crate(Int32?).new(1); d.value.size", ["Int32 | Nil"]),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end

  it "says a type variable is unknown when no argument fixes it" do
    size_receivers(PRELUDE, "d = Free.new(1); d.get.size").should eq(
      ["unknown (free variable: nothing here says what T is)"]
    )
  end

  it "keeps the type variable inside the type that declares it" do
    source = <<-CR
      class Crate(T)
        def initialize(@value : T)
        end

        def value : T
          @value
        end

        def show : Nil
          value.size
        end
      end
      CR

    receiver_of_size(source, "value.size").should eq("T")
  end
end
