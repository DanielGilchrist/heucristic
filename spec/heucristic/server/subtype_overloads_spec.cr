require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

private SOURCE = <<-CR
  module Marked
  end

  class Base
  end

  class Child < Base
    include Marked
  end

  class Other < Base
  end

  class Apart
  end

  class Printer
    def low(x : Child) : Nil # low printer child
    end

    def low(x : Base) : Nil # low printer base
    end

    def shadowed(x : Child) : Nil # shadowed printer child
    end

    def split(x : Base) : Nil # split printer base
    end
  end

  class Loud < Printer
    def show(x : String) : Nil # show string
    end

    def show(x : _) : Nil # show any
    end

    def low(x : Apart) : Nil # low loud apart
    end

    def low(x : Other) : Nil # low loud other
    end

    def shadowed(x : Base) : Nil # shadowed loud base
    end

    def split(x : Child) : Nil # split loud child
    end

    def wide(x : Int64) : Nil # wide int64
    end

    def wide(x : _) : Nil # wide any
    end

    def marked(x : Child) : Nil # marked child
    end

    def marked(x : _) : Nil # marked any
    end
  end

  class Quiet
    def show(x : String) : Nil # quiet string
    end

    def show(x : _) : Nil # quiet any
    end
  end

  def based(x : Base) : Nil # based base
  end

  def based(x : _) : Nil # based any
  end

  def top(x : Apart) : Nil # top apart
  end

  def top(x : Child) : Nil # top child
  end

  def top(x : Base) : Nil # top base
  end

  def near(x : Child) : Nil # near top level
  end

  class Run
    def near(x : Base) : Nil # near own
    end

    def go(
      printer : Loud, either : Loud | Quiet, object : Object?, base : Base, marked : Marked,
      number : Int32, text : String, mix : Child | Marked,
    ) : Nil
      printer.show(object)
      printer.show(text)
      printer.low(base)
      printer.shadowed(base)
      printer.split(base)
      printer.wide(number)
      printer.marked(marked)
      based(mix)
      near(base)
      either.show(object)
      top(base)
      based(marked)
    end
  end
  CR

describe Heucristic::Server::Loop, "definition on a call whose argument may be a subtype" do
  uri = "file:///tmp/heucristic-spec-empty/subtypes.cr"

  {
    "printer.show(object)"   => ["show string", "show any"],
    "printer.show(text)"     => ["show string"],
    "printer.low(base)"      => ["low printer child", "low printer base", "low loud other"],
    "printer.shadowed(base)" => ["shadowed loud base"],
    "printer.split(base)"    => ["split printer base", "split loud child"],
    "printer.wide(number)"   => ["wide any"],
    "printer.marked(marked)" => ["marked child", "marked any"],
    "near(base)"             => ["near own"],
    "based(mix)"             => ["based base", "based any"],
    "either.show(object)"    => ["show string", "show any", "quiet string", "quiet any"],
    "top(base)"              => ["top child", "top base"],
    "based(marked)"          => ["based base", "based any"],
  }.each do |call, expected|
    it "lists what `crystal tool implementations` does for #{call}" do
      client = LspClient.in_process
      client.initialize!("/tmp/heucristic-spec-empty")
      client.await_notification(Notice::Indexed)
      client.open(uri, SOURCE)
      client.await_diagnostics

      lines = SOURCE.lines
      line = lines.index!(&.strip.==(call))
      column = lines[line].index!(call) + (call.index('.').try(&.+(1)) || 0)
      locations = client.definition(uri, line, column).result.try(&.as_a) || Array(JSON::Any).new
      found = locations.map(&.["range"].["start"].["line"].as_i).sort!
      found.map { |index| lines[index].partition("# ")[2] }.should eq(expected)
      client.shutdown
    end
  end

  it "finds a call on a union as a reference of an overload only a subtype reaches" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty")
    client.await_notification(Notice::Indexed)
    client.open(uri, SOURCE)
    client.await_diagnostics

    lines = SOURCE.lines
    line = lines.index!(&.includes?("# quiet string"))
    column = lines[line].index!("show")
    found = client.references(uri, line, column).result.try(&.as_a) || Array(JSON::Any).new
    called = found.map { |item| lines[item["range"]["start"]["line"].as_i].strip }
    called.should contain("either.show(object)")
    client.shutdown
  end
end
