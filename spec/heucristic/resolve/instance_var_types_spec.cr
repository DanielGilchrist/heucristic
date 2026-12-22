require "../../spec_helper"

private VARIABLES = {
  {"or assigned after nil", "Holder", "@or_nil", "Nil | String"},
  {"or assigned, never initialised", "Holder", "@or_only", "String | Nil"},
  {"and assigned", "Holder", "@and", "Int32 | Char"},
  {"multiple assignment after nil", "Holder", "@multi", "Nil | Char"},
  {"assigned outside initialize", "Holder", "@late", "String | Nil"},
  {"assigned in initialize", "Holder", "@early", "Int32"},
  {"plus assigned", "Holder", "@count", "Int32"},
  {"widened parameter", "Holder", "@param", "Int32 | Nil"},
  {"parameter assigned late", "Holder", "@copied", "Int32 | Nil"},
  {"assigned an untyped parameter", "Holder", "@untyped", "Char"},
  {"class variable at type level", "Holder", "@@top", "Int32"},
  {"class variable in initialize", "Holder", "@@inner", "Char | Nil"},
  {"declared by the superclass", "Child", "@declared", "Int32 | String"},
  {"initialised by the superclass", "Child", "@early", "Int32"},
  {"last beside a splat", "Holder", "@last", "Nil | Char"},
  {"second of a multiple assignment", "Holder", "@second", "Nil | Char"},
  {"multiplied in place", "Holder", "@text", "String"},
  {"class variable from a parameter", "Holder", "@@held", "Int32 | Nil"},
  {"parameter assigned a call too", "Holder", "@param_call", "Int32"},
  {"parameter of a free type", "Holder", "@free", "Array(Int32)"},
  {"accessor default", "Holder", "@mode", "Mode"},
}

private SOURCE = <<-CR
  struct Int32
  end

  class Array(T)
  end

  enum Mode
    Fast
  end

  class Holder
    getter mode = Mode::Fast
    @declared : Int32 | String = 1
    @@top = 1

    def initialize(
      @param : Int32, @param_call : Int32, copied : Int32, loose, free : Array(V)
    ) forall V
      @last = nil
      @second = nil
      @text = "a"
      @@held = copied
      @free = [1] of Int32
      @free = free
      @loose = loose
      @or_nil = nil
      @and = 1
      @multi = nil
      @early = 1
      @count = 1
      @untyped = 'c'
      @untyped = loose
      @@inner = 'c'
    end

    def fill(copied : Int32) : Nil
      @or_nil ||= "x"
      @or_only ||= "x"
      @and &&= 'c'
      @multi, other = 'c', 1
      @late = "x"
      @count += 1
      @param = nil
      @param_call = @count
      *rest, @last = 1, "x", 'c'
      first, @second = 1, 'c'
      @element, second = [1] of Int32
      LibC.time(out @written)
      @text *= 3
      @copied = copied
      @mode = Mode::Fast
    end
  end

  class Child < Holder
    def change : Nil
      @declared = "x"
      @early = 2
    end
  end
  CR

private def variable_type(owner : String, name : String) : String
  tree = Heucristic::Syntax.parse(SOURCE, "a.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  workspace.update(
    Heucristic::Index::Collector.collect(
      "a.cr", Heucristic::Document::Text.new(SOURCE), tree, SPEC_CRYSTAL
    )
  )
  types = Heucristic::Resolve::Types.new(workspace)
  methods = Heucristic::Resolve::Methods.new(workspace, types)
  receiver = Heucristic::Resolve::Receiver.new(
    workspace, Heucristic::Index::Shims.new, types, methods
  )
  enclosing = [Heucristic::Index::Public.new(owner)] of Heucristic::Index::Identity
  context = Heucristic::Syntax::Context.new(enclosing, Array(String).new, nil, "a.cr")
  receiver.instance_var(name, context).to_s
end

describe Heucristic::Resolve::InstanceVarTypes do
  VARIABLES.each do |(situation, owner, name, type)|
    it "types one #{situation} as the compiler does: #{type}" do
      variable_type(owner, name).should eq(type)
    end
  end

  {
    {"@loose", "loose"},
    {"@element", "a value heucristic cannot read"},
    {"@written", "a value heucristic cannot read"},
  }.each do |name, value|
    it "asks for a declaration of #{name}, assigned only #{value}" do
      variable_type("Holder", name).should contain("#{name} is assigned #{value} at a.cr")
    end
  end
end
