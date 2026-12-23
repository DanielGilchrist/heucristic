require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

private CONSTRUCTORS = <<-CR
  class Base
  end

  class Child < Base
  end

  class Other < Base
  end

  struct Int32
  end

  class String
  end

  class Made
    def initialize(x : Child) # made child
    end

    def initialize(x : _) # made any
    end
  end

  class Up
    def initialize(x : Child) # up child
    end

    def initialize(x : Base) # up base
    end
  end

  class Inherits < Up
  end

  class Replaces < Up
    def initialize(x : Base) # replaces base
    end
  end

  class Adds < Up
    def self.new(x : Child) : Int32 # adds child
    end
  end

  class Above
    def self.new(x : Child) : Int32 # above child
    end
  end

  class Below < Above
    def initialize(x : Base) # below base
    end
  end

  class Mixed
    def self.new(x : Child) : Int32 # mixed child
    end

    def initialize(x : Base) # mixed base
    end
  end

  class Either
    def initialize(x : Base) # either base
    end

    def initialize(x : Int32) # either int
    end

    def initialize(x : String) # either string
    end
  end

  class Narrow
    def initialize(x : Child) # narrow child
    end

    def self.new(x : Base) : Int32 # narrow base
    end
  end

  class Keeper
    def self.new(x : Base) : Int32 # keeper base
    end

    def initialize(x : Other) # keeper other
    end
  end

  class Holds < Keeper
    def initialize(x : Child) # holds child
    end

    def self.build(x : Base) : Int32 # build base
    end
  end

  class Run
    def go(base : Base, either : Child | Int32) : Nil
      Made.new(base).size
      Inherits.new(base).size
      Replaces.new(base).size
      Adds.new(base).size
      Below.new(base).size
      Mixed.new(base).size
      Either.new(either).size
      Narrow.new(base).size
      Holds.new(base).size
      Holds.build(base).size
    end
  end
  CR

describe Heucristic::Server::Loop, "a constructor whose argument may be a subtype" do
  uri = "file:///tmp/heucristic-spec-empty/constructors.cr"

  {
    {"Made.new(base)", "Made", ["made child", "made any"]},
    {"Inherits.new(base)", "Inherits", ["up child", "up base"]},
    {"Replaces.new(base)", "Replaces", ["replaces base"]},
    {"Adds.new(base)", "Adds | Int32", ["up child", "up base", "adds child"]},
    {"Below.new(base)", "Below", ["below base"]},
    {"Mixed.new(base)", "Int32 | Mixed", ["mixed child", "mixed base"]},
    {"Either.new(either)", "Either", ["either base", "either int"]},
    {"Narrow.new(base)", "Int32 | Narrow", ["narrow child", "narrow base"]},
    {"Holds.new(base)", "Holds", ["holds child"]},
    {"Holds.build(base)", "Int32", ["build base"]},
  }.each do |(call, type, expected)|
    it "lists the overloads the compiler reaches or names for #{call}" do
      client = LspClient.in_process
      client.initialize!("/tmp/heucristic-spec-empty")
      client.await_notification(Notice::Indexed)
      client.open(uri, CONSTRUCTORS)
      client.await_diagnostics

      lines = CONSTRUCTORS.lines
      line = lines.index!(&.includes?(call))
      column = lines[line].index!('.') + 1
      locations = client.definition(uri, line, column).result.try(&.as_a) || Array(JSON::Any).new
      found = locations.map(&.["range"].["start"].["line"].as_i).sort!
      found.map { |index| lines[index].partition("# ")[2] }.should eq(expected)
      client.shutdown
    end

    it "types #{call} as the compiler does: #{type}" do
      found = receiver_of_size(CONSTRUCTORS, "#{call}.size")
      found.split(" | ").sort!.should eq(type.split(" | "))
    end
  end
end
