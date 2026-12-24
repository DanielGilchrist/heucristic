require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  struct Int32
    def +(other : Float64) : Float64
    end

    def -(other : Int32) : Int32
    end

    def -(other : Float64) : Float64
    end

    def /(other : Int32) : Float64
    end

    def >(other : Int32) : Bool
    end

    def <(other : Int32) : Bool
    end

    def ==(other : Int32) : Bool
    end
  end

  struct Float64
    def +(other : Float64) : Float64
    end

    def /(other : Int32) : Float64
    end

    def *(other : Int32) : Float64
    end
  end

  class Array(T)
    def each(&) : Nil
      yield T.new
    end
  end

  def puts(*values : String) : Nil
  end

  def maybe(n : Int32) : Int32 | String | Nil
  end

  def flag(n : Int32) : Bool?
  end

  class Runner
    def keep(&) : Nil
      yield
      nil
    end
  end

  def keep(&block : -> _) : Nil
    block
    nil
  end

  def inlined(&) : Nil
    yield
    nil
  end

  def forwarded(&block : -> _) : Nil
    keep(&block)
  end

  def never_kept(&block) : Nil
    yield
    nil
  end
  CR

describe Heucristic::Resolve::Receiver, "a variable captured by a proc or a kept block" do
  [
    SizedAs.new(%(d = 1; Runner.new.keep { d = "s" }; d = 'c'; d.size), ["Char"]),
    SizedAs.new(
      %(d = 1; d.size; keep { d = "s"; 1 }; d.size),
      ["Int32 | String", "Int32 | String"]
    ),
    SizedAs.new(
      "return unless q; q.size; keep { q = nil; 1 }; q.size",
      ["Int32 | Nil", "Int32 | Nil"]
    ),
    SizedAs.new("return unless q; keep { q; 1 }; q.size", ["Int32"]),
    SizedAs.new(%(d = 1; inlined { d = "s" }; d = 'c'; d.size), ["Char"]),
    SizedAs.new(%(d = 1; forwarded { d = "s" }; d = 'c'; d.size), ["Char | Int32 | String"]),
    SizedAs.new(%(d = 1; never_kept { d = "s" }; d = 'c'; d.size), ["Char"]),
    SizedAs.new(
      "d = maybe(n); keep { d = 1.5; 1 }; if d.is_a?(Int32); d.size; end",
      ["Float64 | Int32 | Nil | String"]
    ),
    SizedAs.new("d = maybe(n); keep { d; 1 }; d = 'c'; d.size", ["Char | Int32 | Nil | String"]),
    SizedAs.new("d = maybe(n); d = 'c'; keep { d; 1 }; d.size", ["Char"]),
    SizedAs.new(
      "d = nil; z = 0; while z < 1; z += 1; d = 1; keep { d; 1 }; d.size; end",
      ["Int32 | Nil"]
    ),
    SizedAs.new(
      %(d = 1; pr = ->(d : String) { d = "x"; d.size; 1 }; d.size),
      ["String", "Int32"]
    ),
    SizedAs.new(%(pr = -> { d = 1; d = "s"; d.size; nil }), ["String"]),
    SizedAs.new(
      %(d = 1; [1].each { keep { d = "s"; 1 } }; d = 'c'; d.size),
      ["Char | Int32 | String"]
    ),
    SizedAs.new(
      %([1, nil].each { |d| next unless d; keep { d = "s"; 1 }; d.size }),
      ["Int32 | Nil | String"]
    ),
    SizedAs.new(
      "[1].each { d = maybe(n); next unless d; keep { d; 1 }; d.size }",
      ["Int32 | String"]
    ),
    SizedAs.new(
      %(d = 1; pr = -> { d = "s"; d.size; nil }; d.size),
      ["Int32 | String", "Int32 | String"]
    ),
    SizedAs.new("d = maybe(n); if d; pr = -> { d.size; nil }; end", ["Int32 | String"]),
    SizedAs.new(%(d = 1; pr = -> { -> { d = "s"; nil }; nil }; d.size), ["Int32 | String"]),
    SizedAs.new(
      "d = nil; [1].each { |x| d = x }; pr = -> { d; nil }; if d; d.size; end",
      ["Int32 | Nil"]
    ),
    SizedAs.new(
      %(d, e = 1, "s"; pr = -> { d, e = 1.5, nil; nil }; d.size; e.size),
      ["Float64 | Int32", "Nil | String"]
    ),
    SizedAs.new(%(d = 1 if n > 1; pr = -> { d = "s"; nil }; d.size), ["Int32 | Nil | String"]),
    SizedAs.new(
      %(d = 1 if n > 1; d.size; d = 1.5; pr = -> { d = "s"; nil }; d.size),
      ["Float64 | Int32 | Nil | String", "Float64 | Int32 | Nil | String"]
    ),
    SizedAs.new(
      %(if n > 1; d = 1; else; d = 1.5; end; pr = -> { d = "s"; nil }; d.size),
      ["Float64 | Int32 | String"]
    ),
    SizedAs.new(
      %(begin; d = 1; rescue; end; keep { d = "s"; 1 }; d.size),
      ["Int32 | Nil | String"]
    ),
    SizedAs.new(
      %(d = 1; pr = -> { d; nil }; d = "s"; pr = -> { d.size; nil }),
      ["Int32 | String"]
    ),
    SizedAs.new("d = 1; pr = -> { d += 1.5; d.size; nil }; d.size",
      ["Float64 | Int32", "Float64 | Int32"]),
    SizedAs.new("d = 1; pr = -> { d -= 1; nil }; d.size", ["Int32"]),
    SizedAs.new("d = 1; pr = -> { d /= 2; nil }; d.size", ["Float64 | Int32"]),
    SizedAs.new("d = nil; pr = -> { d ||= 1; nil }; d.size", ["Int32 | Nil"]),
    SizedAs.new(%(d = 1; pr = -> { d &&= "s"; nil }; d.size), ["Int32 | String"]),
    SizedAs.new("d = 1; keep { d += 1.5; 1 }; d.size", ["Float64 | Int32"]),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end

  it "gives up on a variable that widens every time it is assigned" do
    size_receivers(PRELUDE, "d = 1; pr = -> { d = [d]; nil }; d.size").should eq([
      "unknown (cycle: d widens every time it is assigned, so declare its type)",
    ])
  end
end

describe Heucristic::Resolve::Receiver, "a variable captured by many blocks" do
  it "does not type every assignment again for each block" do
    few = captured_by(3)
    many = captured_by(6)

    small = allocations { receiver_of_size(few, "ran.size") }
    large = allocations { receiver_of_size(many, "ran.size") }

    receiver_of_size(many, "ran.size").should eq("Int32")
    large.should be < small * 6
  end
end

private def captured_by(count : Int32) : String
  blocks = "  once do\n    ran = 0\n    keep { ran -= 1 }\n  end\n" * count
  <<-CR
    #{PRELUDE}
    def once(&) : Nil
      yield
    end

    def keep(&block : -> Int32) : Nil
      block
    end

    once do
      ran = 0
    #{blocks}  once { ran.size }
    end
    CR
end
