require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  module Enumerable(T)
  end

  class Array(T)
    include Enumerable(T)
  end

  struct Tuple(*T)
    include Enumerable(Union(*T))
  end

  class Crate(T)
  end

  class Ints < Crate(Int32)
  end

  class Under(T) < Crate(T)
  end

  def crates : Crate(Int32) | Crate(String)
  end

  def crate : Crate(Int32)
  end

  def arrays : Array(Int32) | Array(String) | Array(Int32 | String) | Nil
  end

  def wide : Array(Int32 | String | Char) | Nil
  end

  def nested : Array(Array(Int32 | String)) | Int32
  end

  def tuples : Tuple(Int32, String) | Tuple(Int32) | Nil
  end

  def bare : Array | Nil
  end
  CR

describe Heucristic::Resolve::Receiver, "a variable tested against an applied generic type" do
  [
    SizedAs.new(
      "d = crates; if d.is_a?(Crate(Int32)); d.size; else; d.size; end",
      ["Crate(Int32)", "Crate(String)"]
    ),
    SizedAs.new(
      "d = crates; if d.is_a?(Under(Int32)); d.size; else; d.size; end",
      ["Under(Int32)", "Crate(Int32) | Crate(String)"]
    ),
    SizedAs.new("d = crate; if d.is_a?(Under(String)); d.size; end", ["NoReturn"]),
    SizedAs.new("d = wide; if d.is_a?(Array(Int32 | String)); d.size; end", ["NoReturn"]),
    SizedAs.new(
      "d = crates; if d.is_a?(Ints); d.size; else; d.size; end",
      ["Ints", "Crate(Int32) | Crate(String)"]
    ),
    SizedAs.new(
      "d = Ints.new; if d.is_a?(Crate(Int32)); d.size; end; if d.is_a?(Crate(String)); d.size; end",
      ["Ints", "NoReturn"]
    ),
    SizedAs.new(
      "d = arrays; case d; when Array(String), Array(String | Int32); 1; when Nil; d.size; " +
      "else; d.size; end",
      ["Nil", "Array(Int32)"]
    ),
    SizedAs.new(
      "d = arrays; if d.is_a?(Array(String | Int32)); d.size; end",
      ["Array(Int32 | String)"]
    ),
    SizedAs.new(
      "d = arrays; if d.is_a?(Enumerable(Int32)); d.size; end",
      ["Array(Int32)"]
    ),
    SizedAs.new(
      "d = nested; if d.is_a?(Array(Array(String | Int32))); d.size; else; d.size; end",
      ["Array(Array(Int32 | String))", "Int32"]
    ),
    SizedAs.new(
      "d = tuples; if d.is_a?(Tuple(Int32)); d.size; else; d.size; end",
      ["Tuple(Int32)", "Nil | Tuple(Int32, String)"]
    ),
  ].each do |row|
    it "types `#{row.body}` (crystal build: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end

  it "keeps a type whose arguments are not written on both sides" do
    body = "d = bare; if d.is_a?(Array(Int32)); d.size; else; d.size; end"
    size_receivers(PRELUDE, body).should eq(["Array", "Array | Nil"])
  end
end
