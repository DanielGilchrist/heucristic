require "../../spec_helper"

private URI_ABSTRACT = "file:///tmp/heucristic-spec/abstract_def.cr"

private SOURCE = <<-CR
  module Finds
    def user : String
      "s"
    end
  end

  module Needs
    abstract def user : String | Int32

    def go : Nil
      user # in the module
    end
  end

  class Both
    include Finds
    include Needs
  end

  class Own
    include Needs

    def user : Int32
      1
    end
  end

  class Unmet
    include Needs
  end

  module Relays
    include Needs
    abstract def user : String
  end

  class Relayed
    include Relays

    def user : String # relayed
      "r"
    end
  end

  class Below < Relayed
    def user : String # below
      "b"
    end
  end

  class Halfway
    include Relays
  end

  abstract class Base
    abstract def name : String | Nil

    def go : Nil
      name # in the class
    end
  end

  class Leaf < Base
    def name : String
      "leaf"
    end
  end

  module Scaled
    abstract def scale(by : Int32) : Nil

    def scale(by : String) : Nil
    end

    def go(by) : Nil
      scale(by) # overloaded
    end
  end

  class Ruler
    include Scaled

    def scale(by : Int32) : Nil # ruler
    end
  end

  module Tuned
    abstract def tune(by : Int32) : Nil

    def tune(by : String) : Nil
    end

    def go(by) : Nil
      tune(by) # partly implemented
    end
  end

  module Labelled
    def label : String
      "plain"
    end
  end

  class Tagged
    include Labelled

    def label : String # tagged
      "tagged"
    end
  end

  module Counted(T)
    def count : Int32
      1
    end
  end

  class Pile
    include Counted(String)

    def count : Int32 # pile
      2
    end
  end

  def show(shown : Labelled, held : Counted(Int32)) : Nil
    shown.label # through a module
    held.count # through a generic module
  end

  def run(both : Both, needs : Needs, unmet : Unmet, leaf : Leaf, half : Halfway) : Nil
    both.user # both
    needs.user # needs
    unmet.user # unmet
    leaf.name # leaf
    half.user # half
  end
  CR

private LINES = SOURCE.lines

private def targets(client : LspClient, marker : String, name : String) : Array(String)
  line = LINES.index!(&.ends_with?("# #{marker}"))
  column = LINES[line].index!(name)
  found = client.definition(URI_ABSTRACT, line, column).result.try(&.as_a?) || raise "no target"
  found.map { |location| LINES[location["range"]["start"]["line"].as_i].strip }.sort!
end

private def type_at(client : LspClient, marker : String, name : String) : String
  line = LINES.index!(&.ends_with?("# #{marker}"))
  hover_text(client.hover(URI_ABSTRACT, line, LINES[line].index!(name))).to_s
end

describe Heucristic::Server::Loop, "abstract defs" do
  it "reaches the defs a call dispatches to, as crystal tool implementations does" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty")
    client.await_notification(Heucristic::Server::Notice::Indexed)
    client.open(URI_ABSTRACT, SOURCE)
    client.await_diagnostics

    inherited = [
      "def user : Int32", "def user : String", "def user : String # below",
      "def user : String # relayed",
    ]
    targets(client, "both", "user").should eq(["def user : String"])
    targets(client, "in the module", "user").should eq(inherited)
    targets(client, "needs", "user").should eq(inherited)
    targets(client, "unmet", "user").should eq(["abstract def user : String | Int32"])
    targets(client, "overloaded", "scale").should eq([
      "def scale(by : Int32) : Nil # ruler", "def scale(by : String) : Nil",
    ])
    targets(client, "half", "user").should eq(["abstract def user : String"])
    targets(client, "leaf", "name").should eq(["def name : String"])
    targets(client, "in the class", "name").should eq(["def name : String"])
    targets(client, "partly implemented", "tune").should eq([
      "abstract def tune(by : Int32) : Nil", "def tune(by : String) : Nil",
    ])
    type_at(client, "in the class", "name").should contain("# Base#name")
    targets(client, "through a module", "label").should eq(
      ["def label : String", "def label : String # tagged"]
    )
    targets(client, "through a generic module", "count").should eq(["def count : Int32"])
    type_at(client, "both", "user").should contain("def user : String\n")
    client.shutdown
  end
end
