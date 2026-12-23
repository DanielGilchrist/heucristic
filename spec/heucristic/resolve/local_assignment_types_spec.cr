require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  struct Int32
    def +(other : Float64) : Float64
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
  CR

describe Heucristic::Resolve::Receiver, "a compound assignment" do
  [
    SizedAs.new("d = 1; d += 1.5; d.size", ["Float64"]),
    SizedAs.new("d = 1; d += 1.5 if n > 1; d.size", ["Float64 | Int32"]),
    SizedAs.new("d = 1; d -= 0.5; d *= 2; d.size", ["Float64"]),
    SizedAs.new("d = 5; d /= 2; d.size", ["Float64"]),
    SizedAs.new("d = maybe(n); d ||= 5; d.size", ["Int32 | String"]),
    SizedAs.new("d = flag(n); d &&= 5; d.size", ["Bool | Int32 | Nil"]),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end

describe Heucristic::Resolve::Receiver, "a variable tested by a loop" do
  [
    SizedAs.new(
      "d = maybe(n); while d; break if n == 1; d = maybe(n); end; d.size",
      ["Int32 | Nil | String"]
    ),
    SizedAs.new(
      "d = maybe(n); until d; break if n == 1; d = maybe(n); end; d.size",
      ["Int32 | Nil | String"]
    ),
    SizedAs.new("d = maybe(n); while d; d = maybe(n); end; d.size", ["Nil"]),
    SizedAs.new("d = maybe(n); while d; [1].each { break }; d = maybe(n); end; d.size", ["Nil"]),
    SizedAs.new(
      "d = maybe(n); while d; while true; break; end; d = maybe(n); end; d.size",
      ["Nil"]
    ),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end

describe Heucristic::Resolve::Receiver, "a variable assigned around a rescue" do
  [
    SizedAs.new(%(d = 1; begin; d = "s"; rescue; d = nil; end; d.size), ["Int32 | Nil | String"]),
    SizedAs.new(
      %(d = 1; begin; d = "s"; rescue; d = 'c'; else; d = 1.5; end; d.size),
      ["Char | Float64 | Int32 | String"]
    ),
    SizedAs.new(
      %(d = 1; begin; d = "s"; ensure; d.size; d = 'c'; end; d.size),
      ["Int32 | String", "Char"]
    ),
    SizedAs.new("d = 1; begin; puts; rescue; return; ensure; d = 'c'; end; d.size", ["Char"]),
    SizedAs.new(
      %(d = 1; begin; d = "s"; rescue ArgumentError; d = 'c'; rescue; return; end; d.size),
      ["Char | Int32 | String"]
    ),
    SizedAs.new(%(d = 1; begin; d = "s"; rescue; return; end; d.size), ["String"]),
    SizedAs.new(
      %(d = 1; begin; d = 'c'; puts; d = "s"; rescue; d.size; else; d.size; end),
      ["Char | Int32 | String", "String"]
    ),
    SizedAs.new(
      %(d = 1; begin; d = "s"; rescue; return; else; d = 'c'; end; d.size),
      ["Char | Int32 | String"]
    ),
    SizedAs.new(
      %(d = 1; begin; d = "s"; rescue; d = 'c'; else; d.size; end; d.size),
      ["String", "Char | Int32 | String"]
    ),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end

describe Heucristic::Resolve::Receiver, "an assignment inside another expression" do
  [
    SizedAs.new("d = maybe(n); d || return; d.size", ["Int32 | String"]),
    SizedAs.new("d = maybe(n); d && return; d.size", ["Nil"]),
    SizedAs.new(%(d = 1; v = d = "s"; d.size; v.size), ["String", "String"]),
    SizedAs.new(%(d = 1; v = (n > 1 ? (d = "s") : 1); d.size), ["Int32 | String"]),
    SizedAs.new(%(d = 1; n > 1 || (d = "s"); d.size), ["Int32 | String"]),
    SizedAs.new(%(d = 1; n > 1 && (d = "s"); d.size), ["Int32 | String"]),
    SizedAs.new(%(d = 1; x = [d = "s"]; d.size), ["String"]),
    SizedAs.new("d = 1; x = n + (d = 2.5); d.size", ["Float64"]),
    SizedAs.new(
      %(d = 1; if n > 1 && (d = "s"); d.size; else; d.size; end; d.size),
      ["Int32 | String", "Int32 | String", "Int32 | String"]
    ),
    SizedAs.new(
      %(d = 1; if n > 1 || (d = "s"); d.size; else; d.size; end; d.size),
      ["Int32 | String", "Int32 | String", "Int32 | String"]
    ),
    SizedAs.new(
      %(d = 1; if (d = "s") && n > 1; d.size; else; d.size; end; d.size),
      ["String", "String", "String"]
    ),
    SizedAs.new(%(d = 1; puts(d = "s", d.size)), ["String"]),
    SizedAs.new("d = maybe(n); return unless d || n > 1; d.size", ["Int32 | Nil | String"]),
    SizedAs.new(
      "d = maybe(n); if d.is_a?(Int32) && n > 1; d.size; else; d.size; end",
      ["Int32", "Int32 | Nil | String"]
    ),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end

describe Heucristic::Resolve::Receiver, "an assignment inside a case" do
  [
    SizedAs.new(%(d = 1; case n; when 1; 1; when (d = "s"); d.size; end), ["String"]),
    SizedAs.new(
      "d = maybe(n); case d; when Int32; puts; when String; d = 1.5; end; d.size",
      ["Float64 | Int32 | Nil"]
    ),
    SizedAs.new(%(d = 1; case puts(d = "s"); when 1; d.size; end; d.size), ["String", "String"]),
    SizedAs.new(
      %(d = 1; case n; when 1, (d = "s"); d.size; else; d.size; end; d.size),
      ["Int32 | String", "Int32 | String", "Int32 | String"]
    ),
    SizedAs.new(
      "d = maybe(n); case d; when Nil; return; when Int32; d = 1.5; end; d.size",
      ["Float64 | String"]
    ),
    SizedAs.new(
      "d = maybe(n); case d; when Int32; d = 1.5; when String; d = 'c'; end; d.size",
      ["Char | Float64 | Nil"]
    ),
    SizedAs.new(
      "d = maybe(n); case d; when Nil; return; when Int32; puts; end; d.size",
      ["Int32 | String"]
    ),
    SizedAs.new(%(d = 1; case n; when 1; d = "s"; else; d = 'c'; end; d.size), ["Char | String"]),
    SizedAs.new(
      "d = maybe(n); case d; in Int32; d = 1.5; in String; d = 'c'; in Nil; return; end; d.size",
      ["Char | Float64"]
    ),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end

describe Heucristic::Resolve::Receiver, "a declared local assigned again later" do
  [
    SizedAs.new(%(d : Int32 | String = 1; d.size; d = "s"; d.size), ["Int32 | String", "String"]),
    SizedAs.new("d : Int32 | String = 1; d.size", ["Int32"]),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end

describe Heucristic::Resolve::Receiver, "a value that is never falsey where it has to be" do
  [
    SizedAs.new(%(d = "s"; if d; else; d.size; end), ["String"]),
    SizedAs.new(%(d = "s"; return if d; d.size), ["String"]),
    SizedAs.new(%(d = 1; d &&= "s"; d.size), ["Int32 | String"]),
    SizedAs.new("return unless n > 1 || (q && !q); q.size", ["Int32 | Nil"]),
    SizedAs.new("d = maybe(n); return if d; d.size", ["Nil"]),
    SizedAs.new("d = flag(n); return if d; d.size", ["Bool | Nil"]),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end
