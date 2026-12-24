require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  struct Int32
    def +(other : Float64) : Float64
    end

    def +(other : Int32) : Int32
    end

    def /(other : Int32) : Float64
    end

    def >(other : Int32) : Bool
    end
  end

  struct Float64
    def +(other : Float64) : Float64
    end

    def /(other : Int32) : Float64
    end

    def <(other : Int32) : Bool
    end
  end

  struct Char
  end

  class String
    def length : Int32
    end

    def to_i : Int32
    end
  end

  struct Float64
    def to_i : Int32
    end
  end

  struct Int32
    def to_i : Int32
    end
  end

  class Object
    def to_s : String
    end
  end

  class Array(T)
    def each(&) : Nil
      yield T.new
    end

    def map(& : T -> U) : Array(U) forall U
    end
  end

  def loop(&) : NoReturn
    while true
      yield
    end
  end
  CR

describe Heucristic::Resolve::Receiver, "a variable a loop assigns" do
  [
    SizedAs.new("x = 1; while n > 0; x += 1.5; end; x.size", ["Float64 | Int32"]),
    SizedAs.new("x = 1; while n > 0; x.size; x += 1.5; end", ["Float64 | Int32"]),
    SizedAs.new("x = 1; while n > 0; x += 1.5; x.size; end", ["Float64"]),
    SizedAs.new("x = 1; until n > 0; x += 1.5; end; x.size", ["Float64 | Int32"]),
    SizedAs.new("x = 1; while n > 0; x /= 2; end; x.size", ["Float64 | Int32"]),
    SizedAs.new("x = 1; while n > 0; x += 1; end; x.size", ["Int32"]),
    SizedAs.new("x = 1; [1].each { x += 1.5 }; x.size", ["Float64 | Int32"]),
    SizedAs.new("x = 1; [1].each { x += 1.5; x.size }", ["Float64"]),
    SizedAs.new("x = 1; [1].each { x.size; x += 1.5 }", ["Float64 | Int32"]),
    SizedAs.new("x = 1; loop { x += 1.5; break if n > 0 }; x.size", ["Float64 | Int32"]),
    SizedAs.new("x = 1; while n > 0; x += 1.5 if n > 1; end; x.size", ["Float64 | Int32"]),
    SizedAs.new("x = 1; while n > 0; x = x.to_s; end; x.size", ["Int32 | String"]),
    SizedAs.new("x = 1; while n > 0; x.size; x = x.to_s; end", ["Int32 | String"]),
    SizedAs.new(
      %(x = 1; while n > 0; x = x.is_a?(Int32) ? "s" : 'c'; end; x.size),
      ["Char | Int32 | String"]
    ),
    SizedAs.new(
      %(x = 1; while n > 0; x = x.is_a?(Int32) ? "s" : 'c'; x.size; end),
      ["Char | String"]
    ),
    SizedAs.new("x = 1; while n > 0; x += 1.5; x = x.to_s.length; end; x.size", ["Int32"]),
    SizedAs.new("x = 1; while n > 0; while n > 1; x += 1.5; end; end; x.size", ["Float64 | Int32"]),
    SizedAs.new(
      "x = nil; while n > 0; x = x ? x + 1.5 : 1; end; x.size",
      ["Float64 | Int32 | Nil"]
    ),
    SizedAs.new("x = 1; while (x += 1.5) < 9; end; x.size", ["Float64"]),
    SizedAs.new(%(x = 1; while n > 0; x = "s"; x = 2; end; x.size), ["Int32"]),
    SizedAs.new(%(x = 1; while n > 0; x.size; x = "s"; x = 2; end), ["Int32"]),
    SizedAs.new(%(x = 1; [1].each { x = "s"; x = 2 }; x.size), ["Int32"]),
    SizedAs.new(
      %(x = 1; while n > 0; x = "s"; break if n > 3; x = 2; end; x.size),
      ["Int32 | String"]
    ),
    SizedAs.new(%(x = 1; while n > 0; x = "s"; next if n > 3; x = 2; end; x.size), ["Int32"]),
    SizedAs.new(
      %(x = 1; while n > 0; x.size; x = "s"; next if n > 3; x = 2; end),
      ["Int32 | String"]
    ),
    SizedAs.new(%(x = 1; while true; x = "s"; break if n > 3; x = 2; end; x.size), ["String"]),
    SizedAs.new("x = 1; while true; x += 1.5; break if n > 3; end; x.size", ["Float64"]),
    SizedAs.new("x = 1; y = 1; while n > 0; x = y; y = x + 1.5; end; x.size", ["Float64 | Int32"]),
    SizedAs.new("x = 1; y = 1; while n > 0; x = y; y = x + 1.5; end; y.size", ["Float64 | Int32"]),
    SizedAs.new(%(x = 1; while x.is_a?(Int32); x.size; x = "s"; end; x.size), ["Int32", "String"]),
    SizedAs.new("x = 1; while x.size && n > 0; x += 1.5; end", ["Float64 | Int32"]),
    SizedAs.new("x = q; while x; x.size; x = q; end; x.size", ["Int32", "Nil"]),
    SizedAs.new("x = q; while x.nil?; x = q; break if n > 3; end; x.size", ["Int32 | Nil"]),
    SizedAs.new(%(x = 1; [1].each { x = "s"; next if n > 3; x = 2 }; x.size), ["Int32 | String"]),
    SizedAs.new(%(x = 1; [1].each { x = "s"; break if n > 3; x = 2 }; x.size), ["Int32 | String"]),
    SizedAs.new(%(x = 1; [1].each { x.size; x = "s"; next if n > 3; x = 2 }), ["Int32 | String"]),
    SizedAs.new(%(x = 1; [1].each { x.size; x = "s"; break if n > 3; x = 2 }), ["Int32"]),
    SizedAs.new("x = 1; [1].each { [2].each { x += 1.5 } }; x.size", ["Float64 | Int32"]),
    SizedAs.new(
      "x = 1; while n > 0; [2].each { x += 1.5 }; x.size; end; x.size",
      ["Float64 | Int32", "Float64 | Int32"]
    ),
    SizedAs.new(%(x = 1; loop { x = "s"; break }; x.size), ["Int32 | String"]),
    SizedAs.new("x = [1].each { |y| break y }; x.size", ["Int32 | Nil"]),
    SizedAs.new("x = [1].each { |y| z = y; break z }; x.size", ["Int32 | Nil"]),
    SizedAs.new("x = [1].each { [\"s\"].each { |y| break y }; break 'c' }; x.size", ["Char | Nil"]),
    SizedAs.new("y = 's'; x = [1].each { |y| break y }; x.size", ["Int32 | Nil"]),
    SizedAs.new(%(x = 1; while true; x = "s"; break; end; x.size), ["String"]),
    SizedAs.new(%(x = 1; while n > 0; x = "s"; return if n > 3; x = 2; end; x.size), ["Int32"]),
    SizedAs.new(
      "x = 1; while n > 0; if n > 1; x += 1.5; else; x = x.to_i; end; end; x.size",
      ["Float64 | Int32"]
    ),
    SizedAs.new(
      %(x = 1; while n > 0; begin; x = "s"; rescue; x = 'c'; end; x = 2; end; x.size),
      ["Int32"]
    ),
    SizedAs.new("x = 1; while n > 0; x = x.to_s; x = x.to_i; end; x.size", ["Int32"]),
    SizedAs.new("x = 1; v = [1].map { x += 1.5 }; x.size", ["Float64 | Int32"]),
    SizedAs.new("x = 1; while n > 0; y = x; x = y + 1.5; end; x.size", ["Float64 | Int32"]),
    SizedAs.new("x = q; until x; n; x = q; end; x.size", ["Int32"]),
    SizedAs.new("x = q; while x; x = q; next if n > 3; x = 'c'; end; x.size", ["Nil"]),
    SizedAs.new(%(x = 1; while n > 0; [2].each { x = "s" }; x = 2; end; x.size), ["Int32"]),
    SizedAs.new(
      %(x = 1; while n > 0; while n > 1; x.size; x = "s"; end; x = 'c'; end; x.size),
      ["Char | Int32 | String", "Char | Int32"]
    ),
    SizedAs.new(
      %(x = 1; while n > 0; case n; when 1; x = "s"; when 2; next; else; x = 'c'; end; end; x.size),
      ["Char | Int32 | String"]
    ),
    SizedAs.new(
      "x = 1; begin; while n > 0; x += 1.5; end; rescue; end; x.size",
      ["Float64 | Int32"]
    ),
    SizedAs.new(
      %(x = 1; while n > 0; begin; x = "s"; rescue; x = 'c'; end; end; x.size),
      ["Char | Int32 | String"]
    ),
    SizedAs.new(
      "x = q; while x && n > 0; x = x + 1.5; x.size; x = q; end; x.size",
      ["Float64", "Int32 | Nil"]
    ),
    SizedAs.new(%(x = 1; while n > 0; n > 1 && break; x = "s"; end; x.size), ["Int32 | String"]),
    SizedAs.new(%(x = 1; while n > 0; x = "s"; [1].each { break }; x = 2; end; x.size), ["Int32"]),
    SizedAs.new(
      %(x = 1; until false; x = "s"; break if n > 3; x = 2; end; x.size),
      ["Int32 | String"]
    ),
    SizedAs.new(
      %(x = 1; while n > 0; begin; x = "s"; break; ensure; x = 2; end; end; x.size),
      ["Int32 | String"]
    ),
    SizedAs.new("x = 1; [1].each { x += 1.5; break }; x.size", ["Float64 | Int32"]),
    SizedAs.new(
      "x = 1; if n > 0; while n > 0; x += 1.5; end; x.size; end; x.size",
      ["Float64 | Int32", "Float64 | Int32"]
    ),
    SizedAs.new(
      %(x = 1; while n > 0; if x.is_a?(Int32); x = "s"; else; x.size; end; end; x.size),
      ["String", "Int32 | String"]
    ),
    SizedAs.new("x = 1; while n > 0; z = x.to_s; x = z; end; x.size", ["Int32 | String"]),
    SizedAs.new("x = 1; [x += 1.5].size; x.size", ["Float64"]),
    SizedAs.new("x = 1; (x += 1.5) > 9; x.size", ["Float64"]),
    SizedAs.new(%(x = 1; while false; x = "s"; end; x.size), ["Int32 | String"]),
    SizedAs.new(
      %(x = 1; y = 1; while n > 0; while n > 1; y = x; x = "s"; end; x = y; end; x.size),
      ["Int32 | String"]
    ),
    SizedAs.new(
      %(x = 1; while n > 0; begin; x = "s"; rescue; x = 'c'; end; ) +
      "x = x.is_a?(Int32) ? 1.5 : 'c'; end; x.size",
      ["Char | Float64 | Int32"]
    ),
    SizedAs.new(
      %(x = 1; while n > 0; [1].each { x = "s" }; break if n > 3; x = 2; end; x.size),
      ["Int32 | String"]
    ),
    SizedAs.new(
      %(x = 1; while n > 0; x.size; x = "s"; break; end; x.size),
      ["Int32 | String", "Int32 | String"]
    ),
    SizedAs.new(
      %(x = 1; [1].each { x.size; x = "s"; break }; x.size),
      ["Int32 | String", "Int32 | String"]
    ),
    SizedAs.new(
      %(x = 1; while false; x = "s"; break if n > 3; x = 2; end; x.size),
      ["Int32 | String"]
    ),
    SizedAs.new(
      %(x = 1; while n > 0; begin; x = "s"; rescue; x = 'c'; end; ) +
      %(if n > 5; x = 1.5; next; end; end; x.size),
      ["Char | Float64 | Int32 | String"]
    ),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end

describe Heucristic::Resolve::Receiver, "a loop it cannot type" do
  it "keeps the reason a value is unknown instead of calling it a cycle" do
    source = <<-CR
      def rate
      end

      def run : Nil
        total = 1
        while true
          total = rate
          total.size
          total = total + 1
        end
      end
      CR

    receiver_of_size(source, "total.size").should contain("rate has no return type restriction")
  end

  it "keeps that reason where the loop starts" do
    source = <<-CR
      def rate
      end

      def run : Nil
        total = 1
        while true
          total.size
          total = rate
        end
      end
      CR

    receiver_of_size(source, "total.size").should contain("rate has no return type restriction")
  end

  it "keeps the reason for a parameter assigned from itself" do
    source = <<-CR
      def run(options) : Nil
        options = options.clone
        options.size
      end
      CR

    receiver_of_size(source, "options.size").should contain("options has no type restriction")
  end

  it "keeps the reason an addition is unknown where the loop starts" do
    source = <<-CR
      #{PRELUDE}
      def rate
      end

      def run : Nil
        total = 1
        while true
          total.size
          total += rate
        end
      end
      CR

    receiver_of_size(source, "total.size").should contain("overloads of `+` do not agree")
  end

  it "gives up on many variables that depend on each other across nested loops" do
    source = <<-CR
      #{PRELUDE}
      def run(n : Int32) : Nil
        a = 1
        b = 1
        c = 1
        d = 1
        while n > 0
          while n > 1
            while n > 2
              while n > 3
                a = b + 1.5
                b = c + 1.5
                c = d + 1.5
                d = a + 1.5
              end
            end
          end
        end
        a.size
      end
      CR

    receiver_of_size(source, "a.size").should contain("depends on too many nested loops")
  end

  it "types two variables that depend on each other across nested loops" do
    source = <<-CR
      #{PRELUDE}
      def run(n : Int32) : Nil
        a = 1
        b = 1
        while n > 0
          while n > 1
            while n > 2
              a = b + 1.5
              b = a + 1.5
            end
          end
        end
        a.size
      end
      CR

    receiver_of_size(source, "a.size").split(" | ").sort!.should eq(["Float64", "Int32"])
  end
end
