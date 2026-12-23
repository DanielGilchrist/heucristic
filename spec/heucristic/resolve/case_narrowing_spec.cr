require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  struct Int32
    def ==(other : Int32) : Bool
    end
  end

  class String
    def upcase : String
    end
  end

  def maybe(n : Int32) : Int32 | String | Nil
  end

  enum Color
    Red
    Green
  end

  def color : Color?
  end

  def puts(*values : String) : Nil
  end
  CR

describe Heucristic::Resolve::Receiver, "a variable a case tests" do
  [
    SizedAs.new(
      "d = maybe(n); case d; when .nil?; d.size; else; d.size; end",
      ["Nil", "Int32 | String"]
    ),
    SizedAs.new(
      "d = maybe(n); case d; when .nil?; 1; when .is_a?(Int32); d.size; else; d.size; end",
      ["Int32", "String"]
    ),
    SizedAs.new(
      "d = maybe(n); case d; when .is_a?(Int32), .nil?; d.size; else; d.size; end",
      ["Int32 | Nil", "String"]
    ),
    SizedAs.new(
      "d = maybe(n); case d; when .responds_to?(:upcase); d.size; else; d.size; end",
      ["String", "Int32 | Nil"]
    ),
    SizedAs.new(
      "d = maybe(n); case {d, n}; when {Int32, String}; d.size; when {Nil, _}; d.size; " +
      "else; d.size; end",
      ["Int32", "Nil", "Int32 | Nil | String"]
    ),
    SizedAs.new(
      "d = maybe(n); case {d, n}; when Nil; 1; else; d.size; end",
      ["Int32 | Nil | String"]
    ),
    SizedAs.new(
      "d = maybe(n); case {n, d}; when {_, _}; d.size; end",
      ["Int32 | Nil | String"]
    ),
    SizedAs.new(
      "d = maybe(n); case d; when 5; 1; when Nil; 2; else; d.size; end",
      ["Int32 | String"]
    ),
    SizedAs.new(
      "d = maybe(n); case d; when 5; 1; when nil; return; end; d.size",
      ["Int32 | Nil | String"]
    ),
    SizedAs.new(
      "d = maybe(n); case d; when nil, 5; return; when 6; 1; end; d.size",
      ["Int32 | String"]
    ),
    SizedAs.new(
      "d = color; case d; when Color::Red; d.size; else; d.size; end",
      ["Color | Nil", "Color | Nil"]
    ),
    SizedAs.new(
      "d = color; case d; in Nil; d.size; in Color::Red; d.size; in Color::Green; d.size; end",
      ["Nil", "Color", "Color"]
    ),
    SizedAs.new("d = maybe(n); case d; when .is_a?(Int32); return; end; d.size", ["Nil | String"]),
    SizedAs.new(
      "case d = maybe(n); when .is_a?(String); d.size; else; d.size; end",
      ["String", "Int32 | Nil"]
    ),
  ].each do |row|
    it "types `#{row.body}` (crystal run: #{row.types.join(", ")})" do
      size_receivers(PRELUDE, row.body).should eq(row.types)
    end
  end
end
