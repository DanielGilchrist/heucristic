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
  {"lazy accessor", "Holder", "@built", "Hash(String, Int32) | Nil"},
  {"lazy class accessor", "Holder", "@@shared", "Array(Int32) | Nil"},
  {"accessor default literal", "Holder", "@sizes", "Array(Int32)"},
  {"hash literal", "Holder", "@names", "Hash(Int32, String)"},
  {"generic type constructed with a block", "Holder", "@filled", "Hash(Int32, String)"},
  {"array literal of two types", "Holder", "@mixed", "Array(Int32 | Char)"},
  {"tuple literal", "Holder", "@pair", "Tuple(Int32, String)"},
  {"named tuple literal", "Holder", "@labels", "NamedTuple(a: Int32, b: String)"},
  {"range literal", "Holder", "@span", "Range(Int32, Int32)"},
  {"nested literal", "Holder", "@nested", "Array(Array(Int32))"},
  {"named collection literal", "Holder", "@set", "Set(Int32)"},
  {"collection of parameters", "Holder", "@copies", "Set(Int32)"},
  {"declared by the compiler on String", "String", "@length", "Int32"},
  {"declared by the compiler on StaticArray", "StaticArray", "@buffer", "T"},
  {"uninitialized in initialize", "Holder", "@blank", "Int32"},
  {"uninitialized at type level", "Holder", "@reserved", "Int32"},
  {"assigned a parameter with a default", "Holder", "@defaulted", "Int32"},
  {"assigned a typed parameter with a default", "Holder", "@stated", "Int32 | Nil"},
  {"assigned a free parameter with a default", "Holder", "@freed", "Array(Char)"},
  {"assigned a narrowed local", "Holder", "@kept", "Char"},
  {"collection literal outside initialize", "Holder", "@lazy", "Array(Int32) | Nil"},
}

private SOURCE = <<-CR
  struct Int32
    def abs : Int32
      self
    end
  end

  class Array(T)
  end

  class String
    def initialize
      @length = 1
    end

    def grow(length : Int32?) : Nil
      @length = length
    end
  end

  struct StaticArray(T, N)
    def fill(value : Char) : Nil
      @buffer = value
    end
  end

  class Set(T)
  end

  enum Mode
    Fast
  end

  class Holder
    property(built) { {} of String => Int32 }
    class_getter(shared) { [1] }
    getter mode = Mode::Fast
    getter sizes = [1, 2]
    @declared : Int32 | String = 1
    @@top = 1
    @reserved = uninitialized Int32

    def initialize(
      @param : Int32, @param_call : Int32, copied : Int32, loose, free : Array(V),
      defaulted = 1, stated : Int32? = 1, freed : Array(V) = Array(Char).new
    ) forall V
      @blank = uninitialized Int32
      @kept = 'c'
      @defaulted = defaulted
      @stated = stated
      @freed = freed
      @last = nil
      @second = nil
      @names = {1 => "a"}
      @filled = Hash(Int32, String).new { |hash, key| hash[key] = "a" }
      @mixed = [1, 'c']
      @pair = {1, "a"}
      @labels = {a: 1, b: "x"}
      @span = 1..2
      @nested = [[1], [2]]
      @set = Set{1}
      @copies = Set{copied, copied}
      @called = [1, copied.abs]
      @keyed = {1 => copied.abs}
      @bounded = 1..copied.abs
      @frees = [free]
      @spread = [*free]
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
      kept = copied > 1 ? "x" : nil
      return unless kept
      @kept = kept
      @blank = 2
      @reserved = 3
      @copied = copied
      copied = 1
      @reused = copied
    end

    def refill(copied : Int32) : Nil
      copied ||= 1
      @refilled = copied
      @or_nil ||= "x"
      @or_only ||= "x"
      @and &&= 'c'
      @multi, other = 'c', 1
      @late = "x"
      @count += 1
      @param = nil
      @param_call = @count
      *rest, @last = 1, 'c'
      *others, @uneven = 1, "x", 'c'
      first, @second = 1, 'c'
      @element, second = [1] of Int32
      LibC.time(out @written)
      @text *= 3
      @lazy = [1]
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
    {"@called", "[1, copied.abs]"},
    {"@keyed", "{1 => copied.abs}"},
    {"@bounded", "1..copied.abs"},
    {"@frees", "[free]"},
    {"@spread", "[*free]"},
    {"@element", "a value heucristic cannot read"},
    {"@written", "a value heucristic cannot read"},
    {"@reused", "copied"},
    {"@refilled", "copied"},
    {"@uneven", "a value heucristic cannot read"},
  }.each do |name, value|
    it "asks for a declaration of #{name}, assigned only #{value}" do
      variable_type("Holder", name).should contain("#{name} is assigned #{value} at a.cr")
    end
  end
end
