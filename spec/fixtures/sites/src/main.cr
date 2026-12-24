macro settings(name)
  HABITAT = [{decl: {{ name }}, example: nil}] of Nil

  class Inner
    def inner : Int32
      1
    end
  end
end

class Mail
  settings foo : String
end

Mail::Inner.new.inner

module Counted
  macro counts(name)
    @{{ name.id }}_count = Slice(Int32).new(1, 0)
    getter {{ name.id }}_rate = 0.5
    @@{{ name.id }}_top = 1

    def {{ name.id }}_first : Int32
      @{{ name.id }}_count[0] + @@{{ name.id }}_top
    end
  end

  macro included
    @closed = false
  end

  macro needs(declaration)
    @{{ declaration.var }} : {{ declaration.type }}

    def {{ declaration.var }}
      @{{ declaration.var }}
    end
  end

  def close : Nil
    @closed = true
  end
end

class Tally(T)
  include Counted
  counts seen
  getter plain = 1

  needs title : String

  def initialize(@value : T, @title : String) : Nil
  end
end

record Row, field : Int32

Tally.new('c', "t").title
Tally.new('c', "t").seen_first

require "shown"

'c'.shown

{% for name in %w(fetch_one fetch_two) %}
  def {{ name.id }}(path : String) : Int32
    path.size
  end
{% end %}

fetch_one("a")

{% for name in %w(scoped_one) %}
  def {{ name.id }}(&)
    with "a" yield
  end
{% end %}

scoped_one { size }

module Halting
  macro stopping(name)
    macro {{ name.id }}(code = 1)
      return
    end
  end

  macro staying(name)
    macro {{ name.id }}(code = 1)
      code
    end
  end

  stopping stops
  staying stays
end

macro defining(name)
  macro {{ name.id }}(code = 1)
    return
  end
end

defining topmost

class Template
  macro setup(type)
    class ::{{ type }}::Query
      SIZE = 1

      def found : Int32
        SIZE
      end
    end
  end
end

require "./hidden_one"
require "./hidden_two"

{% if true %}
  module Holds
    def hold : Nil
      @held = 1
    end
  end

  class Holding
    include Holds
  end
{% end %}

Holding.new.hold

module Coded
end

macro naming_classes
  {% puts "printed while compiling" %}
  alias CodedOrText = Coded.class | String

  class Naming
    @coded : Coded.class = Coded
  end
end

naming_classes
