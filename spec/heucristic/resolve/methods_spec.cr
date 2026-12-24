require "../../spec_helper"

private def lookup(source : String, receiver : String, name : String, arity : Int32) : Array(String)
  call = call_shape(name, arity, false)
  lookup(source, receiver, call).map(&.qualified)
end

private def lookup(
  source : String,
  receiver : String,
  call : Heucristic::Resolve::Methods::CallShape,
) : Array(Heucristic::Index::Def)
  tree = Heucristic::Syntax.parse(source, "a.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  workspace.update(
    Heucristic::Index::Collector.collect(
      "a.cr", Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
    )
  )
  types = Heucristic::Resolve::Types.new(workspace)
  scope = Heucristic::Resolve::Scope::TOP
  resolved = types.resolve(Heucristic::Syntax::Named.new(receiver.split("::"), false), scope)
  Heucristic::Resolve::Methods.new(workspace, types).lookup(resolved, call)
end

private def lookup_meta(
  source : String,
  receiver : String,
  name : String,
  arity : Int32,
) : Array(String)
  call = call_shape(name, arity, false)
  lookup_meta(source, receiver, call).map(&.qualified)
end

private def lookup_meta(
  source : String,
  receiver : String,
  call : Heucristic::Resolve::Methods::CallShape,
) : Array(Heucristic::Index::Def)
  tree = Heucristic::Syntax.parse(source, "a.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  workspace.update(
    Heucristic::Index::Collector.collect(
      "a.cr", Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
    )
  )
  types = Heucristic::Resolve::Types.new(workspace)
  meta = Heucristic::Resolve::MetaRef.new(
    type_ref(receiver)
  )
  Heucristic::Resolve::Methods.new(workspace, types).lookup(meta, call)
end

describe Heucristic::Resolve::Methods, "top-level defs" do
  it "prefers the calling file's private def over a public one of the same name elsewhere" do
    workspace = Heucristic::Index::Workspace.new
    {
      {"a.cr", "private def with_roots(& : Int32 ->) : Nil\nend\n"},
      {"b.cr", "def with_roots(& : String ->) : Nil\nend\n"},
    }.each do |path, source|
      tree = Heucristic::Syntax.parse(source, path)
      raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

      workspace.update(
        Heucristic::Index::Collector.collect(
          path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
        )
      )
    end
    types = Heucristic::Resolve::Types.new(workspace)
    methods = Heucristic::Resolve::Methods.new(workspace, types)
    object = Heucristic::Resolve::TypeRef.of(:object)
    none = Array(Heucristic::Resolve::Resolution).new
    from_a = call_shape(
      "with_roots", 0, true, none, Array(String).new, true, "a.cr"
    )
    methods.lookup(object, from_a).map(&.path).should eq(["a.cr"])
    from_c = call_shape(
      "with_roots", 0, true, none, Array(String).new, true, "c.cr"
    )
    methods.lookup(object, from_c).map(&.path).should eq(["b.cr"])
  end
end

describe Heucristic::Resolve::Methods, "compiled targets" do
  it "answers a project def only to callers compiled in a shared target" do
    workspace = Heucristic::Index::Workspace.new
    {
      {"/p/src/a.cr", "class Foo\n  def bar : Int32\n    1\n  end\nend\n"},
      {"/p/bench/b.cr", "class Foo\n  def bar : String\n    \"x\"\n  end\nend\n"},
    }.each do |path, source|
      tree = Heucristic::Syntax.parse(source, path)
      raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

      workspace.update(
        Heucristic::Index::Collector.collect(
          path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
        )
      )
    end
    types = Heucristic::Resolve::Types.new(workspace)
    methods = Heucristic::Resolve::Methods.new(workspace, types)
    targets = {
      Heucristic::Index::MacroTarget::Main  => Set{"/p/src/a.cr", "/p/src/main.cr"},
      Heucristic::Index::MacroTarget::Loose => Set{"/p/bench/b.cr"},
    }
    methods.compiled(Heucristic::Resolve::Compiled.new(targets, Array(String).new))
    foo = type_ref("Foo")
    methods.named_on(foo, "bar", "/p/src/main.cr").map(&.path).should eq(["/p/src/a.cr"])
    methods.named_on(foo, "bar", "/p/bench/b.cr").map(&.path).should eq(["/p/bench/b.cr"])
    methods.named_on(foo, "bar", "/p/script/other.cr").map(&.path).size.should eq(2)
  end

  it "gives a file no program requires the methods only another program defines" do
    workspace = Heucristic::Index::Workspace.new
    {
      {"/p/src/a.cr", "class Foo\n  def bar : Int32\n    1\n  end\nend\n"},
      {"/p/src/hook.cr", "class Foo\n  def baz : Int32\n    1\n  end\nend\n"},
    }.each do |path, source|
      tree = Heucristic::Syntax.parse(source, path)
      raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

      workspace.update(
        Heucristic::Index::Collector.collect(
          path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
        )
      )
    end
    methods = Heucristic::Resolve::Methods.new(workspace, Heucristic::Resolve::Types.new(workspace))
    targets = {
      Heucristic::Index::MacroTarget::Main  => Set{"/p/src/a.cr", "/p/src/main.cr"},
      Heucristic::Index::MacroTarget::Loose => Set{"/p/src/hook.cr"},
    }
    methods.compiled(Heucristic::Resolve::Compiled.new(targets, Array(String).new))
    foo = type_ref("Foo")
    methods.named_on(foo, "bar", "/p/src/hook.cr").map(&.path).should eq(["/p/src/a.cr"])
    methods.named_on(foo, "baz", "/p/src/main.cr").should be_empty
  end

  it "tells a class method a loose file writes from an instance method of the same name" do
    workspace = Heucristic::Index::Workspace.new
    {
      {"/p/src/a.cr", "class Foo\n  include Named\n  def bar : Int32\n    1\n  end\nend\n"},
      {"/p/src/named.cr", "module Named\nend\n"},
      {"/p/src/hook.cr", "class Foo\n  def self.bar : Int32\n    1\n  end\nend\n"},
    }.each do |path, source|
      tree = Heucristic::Syntax.parse(source, path)
      raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

      workspace.update(
        Heucristic::Index::Collector.collect(
          path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
        )
      )
    end
    methods = Heucristic::Resolve::Methods.new(workspace, Heucristic::Resolve::Types.new(workspace))
    foo = type_ref("Foo")
    main = Set{"/p/src/a.cr", "/p/src/named.cr"}
    methods.compiled(Heucristic::Resolve::Compiled.new({
      Heucristic::Index::MacroTarget::Main  => main,
      Heucristic::Index::MacroTarget::Loose => Set{"/p/src/hook.cr"},
    }, Array(String).new))
    methods.named_on(foo, "bar", "/p/src/hook.cr").map(&.path).should eq(["/p/src/a.cr"])

    methods.compiled(Heucristic::Resolve::Compiled.new({
      Heucristic::Index::MacroTarget::Main  => main,
      Heucristic::Index::MacroTarget::Loose => Set{"/p/other.cr"},
    }, Array(String).new))
    methods.concrete_includers(type_ref("Named"), "/p/other.cr").map(&.to_s).should eq(["Foo"])
  end
end

private def hidden_meta(path : String) : Heucristic::Resolve::MetaRef
  Heucristic::Resolve::MetaRef.new(type_ref(private_type("Hidden", path)))
end

private def builds(methods : Heucristic::Resolve::Methods, caller_path : String) : Array(String)
  methods.named_on(hidden_meta(caller_path), "build", caller_path).map(&.signature)
end

private def private_generated_methods(*declared : {String, String}) : Heucristic::Resolve::Methods
  workspace = Heucristic::Index::Workspace.new
  declared.each do |path, _|
    source = "private struct Hidden\nend\n"
    tree = Heucristic::Syntax.parse(source, path)
    raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

    workspace.update(
      Heucristic::Index::Collector.collect(
        path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
      )
    )
  end
  generated = Heucristic::Index::MacroTarget::Spec.generated_path
  source = declared.map { |_, type| "struct Hidden\n  def self.build : #{type}\n  end\nend\n" }.join
  sites = declared.map_with_index do |_, index|
    Heucristic::Index::MacroSite.new(
      index * 4 + 2, "Hidden", "build", true, "make", nil, nil, nil, nil, nil
    )
  end.to_a
  tree = Heucristic::Syntax.parse(source, generated)
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  text = Heucristic::Document::Text.new(source)
  private_lines = Hash(Int32, String).new
  declared.each_with_index { |(path, _), index| private_lines[index * 4 + 1] = path }
  privacy = Heucristic::Index::GeneratedPrivacy.new(private_lines)
  collected = Heucristic::Index::Collector.collect(generated, text, tree, SPEC_CRYSTAL, privacy)
  shims = Heucristic::Index::Shims.new
  loaded = Heucristic::Index::LoadedFiles.new(declared.map(&.[0]).to_set, Array(String).new)
  workspace.update(Heucristic::Index::Generated.merge(
    collected, sites, workspace, shims, loaded
  ))
  Heucristic::Resolve::Methods.new(workspace, Heucristic::Resolve::Types.new(workspace))
end

describe Heucristic::Resolve::Methods, "file-private types" do
  it "answers a file-private type's methods only from its own file" do
    workspace = Heucristic::Index::Workspace.new
    {
      {"a.cr", "private record Ends, local : Int32\n"},
      {"b.cr", "private record Ends, local : String\n"},
    }.each do |path, source|
      tree = Heucristic::Syntax.parse(source, path)
      raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

      workspace.update(
        Heucristic::Index::Collector.collect(
          path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
        )
      )
    end
    types = Heucristic::Resolve::Types.new(workspace)
    methods = Heucristic::Resolve::Methods.new(workspace, types)
    ["a.cr", "b.cr"].each do |path|
      ends = type_ref(private_type("Ends", path))
      methods.named_on(ends, "local").map(&.path).should eq([path])
    end
    public_ends = type_ref("Ends")
    methods.named_on(public_ends, "local").should be_empty
  end

  it "answers a macro-generated def of a file-private type from the declaring file" do
    methods = private_generated_methods({"a.cr", "Int32"})
    builds(methods, "a.cr").should eq(["def self.build : Int32"])
  end

  it "builds the default constructor of same-named file-private types in each file" do
    methods = private_generated_methods({"a.cr", "Int32"}, {"b.cr", "String"})
    ["a.cr", "b.cr"].each do |caller_path|
      found = methods.named_on(hidden_meta(caller_path), "new", caller_path)
      found.map(&.path).should eq([caller_path])
    end
  end

  it "keeps the generated defs of same-named file-private types apart" do
    methods = private_generated_methods({"a.cr", "Int32"}, {"b.cr", "String"})
    builds(methods, "a.cr").should eq(["def self.build : Int32"])
    builds(methods, "b.cr").should eq(["def self.build : String"])
  end
end

describe Heucristic::Resolve::Methods do
  source = <<-CR
    module Greets
      def greet(name : String) : String
        name
      end
    end

    class Animal
      def speak : String
        "..."
      end

      def greet(name : String, times : Int32) : String
        name
      end
    end

    class Dog < Animal
      include Greets

      def initialize(@name : String) : Nil
      end

      def speak : String
        "woof"
      end

      def self.stray : Dog
        new("?")
      end
    end
    CR

  it "prefers the type's own def over an ancestor's" do
    lookup(source, "Dog", "speak", 0).should eq(["Dog#speak"])
  end

  it "walks the ancestors in order and stops at the first level with a match" do
    lookup(source, "Dog", "greet", 1).should eq(["Greets#greet"])
    lookup(source, "Dog", "greet", 2).should eq(["Animal#greet"])
  end

  it "returns nothing when no def fits" do
    lookup(source, "Dog", "fetch", 0).should be_empty
    lookup(source, "Dog", "speak", 3).should be_empty
  end

  it "finds class methods on the metaclass and maps new to initialize" do
    lookup_meta(source, "Dog", "stray", 0).should eq(["Dog.stray"])
    lookup_meta(source, "Dog", "new", 1).should eq(["Dog#initialize"])
    lookup_meta(source, "Dog", "speak", 0).should be_empty
  end

  it "finds instance defs of an extended module on the metaclass, including extend self" do
    source = <<-CR
      module Helpers
        def helper : Int32
        end
      end

      module Fibers
        extend self
        extend Helpers

        def detach(name : String) : Nil
        end
      end

      class Base
        extend Helpers
      end

      class Child < Base
      end
      CR
    lookup_meta(source, "Fibers", "detach", 1).should eq(["Fibers#detach"])
    lookup_meta(source, "Fibers", "helper", 0).should eq(["Helpers#helper"])
    lookup_meta(source, "Child", "helper", 0).should eq(["Helpers#helper"])
    lookup(source, "Fibers", "detach", 1).should eq(["Fibers#detach"])
  end

  it "never reaches the new of an extended module (compiler: inherited initialize wins)" do
    source = <<-CR
      module Factory
        def new(x : Int32) : String
        end
      end

      class Parent
        def initialize(x : Int32)
        end
      end

      class Child < Parent
        extend Factory
      end

      class Lone
        extend Factory
      end
      CR
    lookup_meta(source, "Child", "new", 1).should eq(["Parent#initialize"])
    lookup_meta(source, "Lone", "new", 1).should be_empty
  end

  it "does not reach an extended new on a class with no initialize (compiler: Lone)" do
    source = <<-CR
      module Factory
        def new : String
        end
      end

      class Lone
        extend Factory
      end
      CR
    lookup_meta(source, "Lone", "new", 0).should eq(["Lone.new"])
  end

  it "never reaches the allocate of an extended module (the compiler's primitive wins)" do
    source = <<-CR
      module Pool
        def allocate : Int32
        end
      end

      class Lone
        extend Pool
      end

      class Own
        extend Pool

        def self.allocate : Float64
        end
      end
      CR
    lookup_meta(source, "Lone", "allocate", 0).should be_empty
    lookup_meta(source, "Own", "allocate", 0).should eq(["Own.allocate"])
  end

  it "reaches an allocate only on the class that defines it, or on a module" do
    source = <<-CR
      class Par
        def self.allocate : Int32
        end
      end

      class Chi < Par
      end

      module SelfEx
        extend self

        def allocate : String
        end
      end
      CR
    lookup_meta(source, "Par", "allocate", 0).should eq(["Par.allocate"])
    lookup_meta(source, "Chi", "allocate", 0).should be_empty
    lookup_meta(source, "SelfEx", "allocate", 0).should eq(["SelfEx#allocate"])
  end

  it "does not extend a class's metaclass with the extend self of a module it includes" do
    source = <<-CR
      module Checks
        extend self
      end

      class Operation
        include Checks

        def run : Nil
        end
      end

      class Save < Operation
      end
      CR
    lookup_meta(source, "Save", "run", 0).should be_empty
    lookup_meta(source, "Operation", "run", 0).should be_empty
  end

  it "separates a yielding def from its block-less overload" do
    source = <<-CR
      class List
        def each : Int32
        end

        def each(& : Int32 ->) : Nil
        end
      end
      CR
    tree = Heucristic::Syntax.parse(source, "a.cr")
    raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)
    workspace = Heucristic::Index::Workspace.new
    workspace.update(
      Heucristic::Index::Collector.collect(
        "a.cr", Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
      )
    )
    types = Heucristic::Resolve::Types.new(workspace)
    methods = Heucristic::Resolve::Methods.new(workspace, types)
    list = type_ref("List")

    with_block = methods.lookup(list, call_shape("each", 0, true))
    without = methods.lookup(list, call_shape("each", 0, false))
    with_block.map(&.signature).should eq(["def each(& : Int32 ->) : Nil"])
    without.map(&.signature).should eq(["def each : Int32"])
  end

  it "prefers an overload with restricted parameters over an unrestricted one" do
    source = <<-CR
      class Calc
        def min(a : Float64, b : Float64) : Float64
        end

        def min(a, b)
        end

        def min(a : Float32, b : Float32) : Float32
        end
      end
      CR
    float = type_ref("Float64")
    unknown = Heucristic::Resolve::Unknown.new(:no_annotation, "x")
    floats = [float, float] of Heucristic::Resolve::Resolution
    unknowns = [unknown, unknown] of Heucristic::Resolve::Resolution
    typed = call_shape("min", 2, false, floats)
    untyped = call_shape("min", 2, false, unknowns)
    lookup(source, "Calc", typed).map(&.signature).should eq(
      ["def min(a : Float64, b : Float64) : Float64"]
    )
    lookup(source, "Calc", untyped).size.should eq(3)
  end

  it "matches splat and keyword-only parameters the way the compiler does" do
    source = <<-CR
      class Dir
        def self.glob(*patterns : String, match : Int32 = 0, follow : Bool = false) : Array(String)
        end

        def self.glob(patterns : Array(String), match : Int32 = 0) : Array(String)
        end

        def self.glob(*patterns : String, hidden : Bool, follow : Bool = false) : Array(Int32)
        end
      end
      CR
    string = type_ref("String")
    one = call_shape(
      "glob", 1, false, [string] of Heucristic::Resolve::Resolution
    )
    hidden = call_shape(
      "glob", 1, false, [string] of Heucristic::Resolve::Resolution, ["hidden"]
    )
    lookup_meta(source, "Dir", one).map(&.return_type.to_s).should eq(["Array(String)"])
    lookup_meta(source, "Dir", hidden).map(&.return_type.to_s).should eq(["Array(Int32)"])
  end

  it "admits a symbol literal for an enum parameter, as the compiler autocasts it" do
    source = <<-CR
      enum Origin
        Declared
        Assigned
      end

      class Store
        def record(name : String, origin : Origin) : Nil
        end

        def record(name : String, origin : String) : String
        end
      end
      CR
    string = type_ref("String")
    symbol = type_ref("Symbol")
    call = call_shape(
      "record", 2, false, [string, symbol] of Heucristic::Resolve::Resolution
    )
    lookup(source, "Store", call).map(&.signature).should eq(
      ["def record(name : String, origin : Origin) : Nil"]
    )
  end

  it "lets named arguments satisfy positional parameters, as record constructors are called" do
    source = <<-CR
      class Point
        def initialize(x : Int32, y : Int32, label : String = "p") : Nil
        end
      end
      CR
    int = type_ref("Int32")
    by_name = call_shape(
      "new", 0, false, Array(Heucristic::Resolve::Resolution).new, ["x", "y"]
    )
    mixed = call_shape(
      "new", 1, false, [int] of Heucristic::Resolve::Resolution, ["y", "label"]
    )
    missing = call_shape(
      "new", 0, false, Array(Heucristic::Resolve::Resolution).new, ["x"]
    )
    too_many = call_shape(
      "new", 3, false, [int, int, int] of Heucristic::Resolve::Resolution, ["x"]
    )
    lookup_meta(source, "Point", by_name).size.should eq(1)
    lookup_meta(source, "Point", mixed).size.should eq(1)
    lookup_meta(source, "Point", missing).should be_empty
    lookup_meta(source, "Point", too_many).should be_empty
  end
end

describe Heucristic::Resolve::Methods, "virtual receivers" do
  it "dispatches over the concrete subclasses a caller's target loads" do
    workspace = Heucristic::Index::Workspace.new
    {
      {"/p/src/extra.cr", "class Square < Shape\nend\n"},
      {"/p/src/a.cr", "abstract class Shape\nend\n\nclass Circle < Shape\nend\n"},
    }.each do |path, source|
      tree = Heucristic::Syntax.parse(source, path)
      raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

      workspace.update(
        Heucristic::Index::Collector.collect(
          path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
        )
      )
    end
    types = Heucristic::Resolve::Types.new(workspace)
    methods = Heucristic::Resolve::Methods.new(workspace, types)
    targets = {Heucristic::Index::MacroTarget::Main => Set{"/p/src/a.cr", "/p/src/main.cr"}}
    methods.compiled(Heucristic::Resolve::Compiled.new(targets, Array(String).new))
    shape = type_ref("Shape")
    methods.virtual_receivers(shape, "/p/src/main.cr").map(&.to_s).should eq(["Circle"])
    methods.virtual_receivers(shape, nil).map(&.to_s).should eq(["Circle", "Square"])
    metaclass = Heucristic::Resolve::MetaRef.new(shape)
    methods.virtual_receivers(metaclass, nil).map(&.to_s).should eq(
      ["Circle.class", "Square.class"]
    )
  end

  it "treats the compiler's abstract builtins as virtual over their builtin subtypes" do
    workspace = Heucristic::Index::Workspace.new
    types = Heucristic::Resolve::Types.new(workspace)
    methods = Heucristic::Resolve::Methods.new(workspace, types)
    float = type_ref("Float")
    methods.abstract_class?(public_type("Float")).should be_true
    methods.virtual_receivers(float, nil).map(&.to_s).should eq(["Float32", "Float64"])
  end
end

private def platform_source(handle : String) : String
  <<-CR
    module System
      def self.handle : #{handle}
      end
    end

    lib LibC
      struct Limit
      end
    end
    CR
end

describe Heucristic::Resolve::Methods, "loaded files" do
  it "answers only from the declaration a caller's target loads, default constructors too" do
    workspace = Heucristic::Index::Workspace.new
    {
      {"/std/unix.cr", platform_source("Int32")},
      {"/std/win32.cr", platform_source("UInt64")},
    }.each do |path, source|
      tree = Heucristic::Syntax.parse(source, path)
      raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

      workspace.update(
        Heucristic::Index::Collector.collect(
          path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
        )
      )
    end
    types = Heucristic::Resolve::Types.new(workspace)
    methods = Heucristic::Resolve::Methods.new(workspace, types)
    targets = {Heucristic::Index::MacroTarget::Main => Set{"/p/src/main.cr", "/std/unix.cr"}}
    methods.compiled(Heucristic::Resolve::Compiled.new(targets, Array(String).new))
    system = Heucristic::Resolve::MetaRef.new(type_ref("System"))
    methods.named_on(system, "handle", "/p/src/main.cr").map(&.path).should eq(["/std/unix.cr"])
    limit = Heucristic::Resolve::MetaRef.new(type_ref("LibC::Limit"))
    methods.named_on(limit, "new", "/p/src/main.cr").map(&.path).should eq(["/std/unix.cr"])
  end
end

describe Heucristic::Resolve::Methods, "abstract defs" do
  source = <<-CR
    class Object
      def tag : Char
      end
    end

    module Tagged
      abstract def tag : String
    end

    module Named
      abstract def size(unit : Int32) : Int32
      def size(unit : String) : String
      end
    end

    class Root
      def name : Char
      end

      def size(unit : Char) : Nil
      end
    end

    abstract class Base < Root
      include Named
      abstract def name : String
    end
    CR

  it "passes an abstract def for one the superclass has (crystal run: Char)" do
    lookup(source, "Base", "name", 0).should eq(["Root#name"])
  end

  it "keeps a module's abstract def over one on Object (crystal run: String)" do
    lookup(source, "Tagged", "tag", 0).should eq(["Tagged#tag"])
  end

  it "stops at a level that also has a def with a body" do
    lookup(source, "Base", "size", 1).should eq(["Named#size", "Named#size"])
  end

  it "lists the includers a caller's target loads" do
    workspace = Heucristic::Index::Workspace.new
    {
      {"/p/needs.cr", "module Needs\nend\n"},
      {"/p/used.cr", "class Used\n  include Needs\nend\n"},
      {"/p/other.cr", "class Other\n  include Needs\nend\n"},
      {"/p/base.cr", "abstract class Base\n  include Needs\nend\n"},
    }.each do |path, text|
      tree = Heucristic::Syntax.parse(text, path)
      raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

      workspace.update(
        Heucristic::Index::Collector.collect(
          path, Heucristic::Document::Text.new(text), tree, SPEC_CRYSTAL
        )
      )
    end
    types = Heucristic::Resolve::Types.new(workspace)
    methods = Heucristic::Resolve::Methods.new(workspace, types)
    loaded = Set{"/p/needs.cr", "/p/used.cr", "/p/base.cr"}
    targets = {Heucristic::Index::MacroTarget::Main => loaded}
    methods.compiled(Heucristic::Resolve::Compiled.new(targets, Array(String).new))
    needs = type_ref("Needs")
    methods.concrete_includers(needs, "/p/needs.cr").map(&.to_s).should eq(["Used"])
    methods.concrete_includers(needs, nil).map(&.to_s).should eq(["Other", "Used"])
  end
end

describe Heucristic::Resolve::Methods, "new next to initialize" do
  source = <<-CR
    class Handler
      def initialize(dir : String, @flag : Bool = true)
      end

      def self.new(dir : String, flag = true)
      end
    end
    CR

  it "keeps initialize beside an explicit self.new with unrestricted parameters" do
    call = call_shape("new", 1, false)
    lines = lookup_meta(source, "Handler", call).map(&.name_span.start_line)

    lines.should contain(1)
  end
end

describe Heucristic::Resolve::Methods, "new on a subclass with its own initialize" do
  source = <<-CR
    class Parent
      def self.new(x : Int32)
      end
    end

    class Child < Parent
      def initialize(x)
      end
    end
    CR

  it "picks the closer initialize over an inherited explicit self.new" do
    call = call_shape("new", 1, false)
    found = lookup_meta(source, "Child", call)

    found.map(&.qualified).should eq(["Child#initialize"])
  end
end

describe Heucristic::Resolve::Methods, "include and extend order" do
  it "finds the def of the module included last" do
    source = <<-CR
      module L; def f : Int32; 1; end; end
      module R; def f : String; "r"; end; end
      class C
        include R
        include L
      end
      CR
    lookup(source, "C", "f", 0).should eq(["L#f"])
  end

  it "keeps the first include of a module repeated later (include X, Y, X finds Y)" do
    source = <<-CR
      module X; def f : Int32; 1; end; end
      module Y; def f : String; "y"; end; end
      class C
        include X
        include Y
        include X
      end
      CR
    lookup(source, "C", "f", 0).should eq(["Y#f"])
  end

  it "finds the class method of the module extended last" do
    source = <<-CR
      module X; def f : Int32; 1; end; end
      module Y; def f : String; "y"; end; end
      class C
        extend X
        extend Y
      end
      CR
    lookup_meta(source, "C", "f", 0).should eq(["Y#f"])
  end

  it "keeps the first extend of a module repeated later (extend X, Y, X finds Y)" do
    source = <<-CR
      module X; def f : Int32; 1; end; end
      module Y; def f : String; "y"; end; end
      class C
        extend X
        extend Y
        extend X
      end
      CR
    lookup_meta(source, "C", "f", 0).should eq(["Y#f"])
  end

  it "skips an extended module whose def rejects the argument for an earlier one that accepts it" do
    source = <<-CR
      class Buffer
      end
      module Base
        def bytes(count : Int32 = 16) : String
          "b"
        end
      end
      module Secure
        extend Base
        extend self

        def bytes(buffer : Buffer) : Nil
        end
      end
      CR
    count = Heucristic::Resolve::TypeRef.of(:int32)
    arguments = [count] of Heucristic::Resolve::Resolution
    call = call_shape("bytes", 1, false, arguments)
    lookup_meta(source, "Secure", call).map(&.qualified).should eq(["Base#bytes"])
  end

  it "reports both defs when extends in different files do not say which came last" do
    files = [
      {"a.cr", "module X; def f : Int32; 1; end; end\nclass C\n  extend X\nend\n"},
      {"c.cr", "module Y; def f : String; \"y\"; end; end\n"},
      {"b.cr", "class C\n  extend Y\nend\n"},
    ]
    workspace = Heucristic::Index::Workspace.new
    files.each do |path, source|
      tree = Heucristic::Syntax.parse(source, path)
      raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

      workspace.update(
        Heucristic::Index::Collector.collect(
          path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
        )
      )
    end
    types = Heucristic::Resolve::Types.new(workspace)
    meta = Heucristic::Resolve::MetaRef.new(
      type_ref("C")
    )
    call = call_shape("f", 0, false)
    found = Heucristic::Resolve::Methods.new(workspace, types).lookup(meta, call)
    found.map(&.qualified).sort!.should eq(["X#f", "Y#f"])
  end
end

describe Heucristic::Resolve::Methods, "missing" do
  it "names the unknown include order instead of claiming the method does not exist" do
    sources = {
      "mods.cr" => "module A\n  def f; end\nend\nmodule B\n  def f; end\nend\n",
      "a.cr"    => "class C\n  include A\nend\n",
      "b.cr"    => "class C\n  include B\nend\n",
    }
    workspace = Heucristic::Index::Workspace.new
    sources.each do |path, source|
      tree = Heucristic::Syntax.parse(source, path)
      raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

      workspace.update(
        Heucristic::Index::Collector.collect(
          path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
        )
      )
    end
    types = Heucristic::Resolve::Types.new(workspace)
    receiver = type_ref("C")
    answer = Heucristic::Resolve::Methods.new(workspace, types).missing("f", receiver)
    answer.detail.should contain("unknown order")
    answer.reason.ambiguous?.should be_true
  end
end

describe Heucristic::Resolve::Methods, "dispatch on union arguments" do
  source = <<-CR
    class Base
      def same(other) : Int32
      end
    end

    module Twice
      def same(other : Text) : Symbol
      end
    end

    class Text < Base
      include Twice

      def same(other : Text) : Bool
      end
    end

    class Blank
    end
    CR

  it "lists each member's overload and the ancestor overloads up to full coverage" do
    tree = Heucristic::Syntax.parse(source, "a.cr")
    raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

    workspace = Heucristic::Index::Workspace.new
    workspace.update(
      Heucristic::Index::Collector.collect(
        "a.cr", Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
      )
    )
    types = Heucristic::Resolve::Types.new(workspace)
    text = type_ref("Text")
    blank = type_ref("Blank")
    either = Heucristic::Resolve::UnionRef.new([text, blank] of Heucristic::Resolve::Resolution)
    call = call_shape(
      "same", 1, false, [either] of Heucristic::Resolve::Resolution
    )
    found = Heucristic::Resolve::Methods.new(workspace, types).dispatch(text, call)
    found.map(&.qualified).sort!.should eq(["Base#same", "Text#same", "Twice#same"])
  end
end

describe Heucristic::Resolve::Methods, "dispatch on union receivers with union arguments" do
  source = <<-CR
    class Base
      def same(other) : Bool
      end
    end

    module Twice
      def same(other : Text) : Bool
      end
    end

    class Text < Base
      include Twice

      def same(other : Text) : Bool
      end
    end

    class Blank < Base
      def same(other : Blank) : Bool
      end
    end
    CR

  it "walks each member's overloads to full coverage (compiler: Time? == Time?)" do
    tree = Heucristic::Syntax.parse(source, "a.cr")
    raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

    workspace = Heucristic::Index::Workspace.new
    workspace.update(
      Heucristic::Index::Collector.collect(
        "a.cr", Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
      )
    )
    types = Heucristic::Resolve::Types.new(workspace)
    members = [type_ref("Text"), type_ref("Blank")] of Heucristic::Resolve::Resolution
    either = Heucristic::Resolve::UnionRef.new(members)
    call = call_shape("same", 1, false, [either] of Heucristic::Resolve::Resolution)
    found = Heucristic::Resolve::Methods.new(workspace, types).dispatch(either, call)
    found.map(&.qualified).sort!.should eq(
      ["Base#same", "Blank#same", "Text#same", "Twice#same"]
    )
  end
end

METACLASS_SOURCE = <<-CR
  module Walkable
  end

  class Animal
  end

  class Dog < Animal
  end

  class Robot
    include Walkable
  end

  class Decoder
    def self.decode(kind : Dog.class, bytes : String) : Dog
    end

    def self.decode(kind : Robot.class, bytes : String) : Robot
    end
  end
  CR

private def metaclass_methods(source : String) : Heucristic::Resolve::Methods
  tree = Heucristic::Syntax.parse(source, "a.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  workspace.update(
    Heucristic::Index::Collector.collect(
      "a.cr", Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
    )
  )
  Heucristic::Resolve::Methods.new(workspace, Heucristic::Resolve::Types.new(workspace))
end

private def metaclass_of(name : String) : Heucristic::Resolve::MetaRef
  Heucristic::Resolve::MetaRef.new(type_ref(name))
end

private def admits_metaclass?(
  restriction : Heucristic::Resolve::Resolution,
  argument : Heucristic::Resolve::Resolved,
) : Bool
  metaclass_methods(METACLASS_SOURCE).admits?(restriction, argument)
end

describe Heucristic::Resolve::Methods, "metaclass arguments" do
  it "drops the overload whose metaclass restriction does not match the argument" do
    string = type_ref("String")
    {"Robot", "Dog"}.each do |name|
      call = call_shape(
        "decode", 2, false, [metaclass_of(name), string] of Heucristic::Resolve::Resolution
      )
      lookup_meta(METACLASS_SOURCE, "Decoder", call).map(&.return_type.to_s).should eq([name])
    end
  end

  it "rejects an unrelated metaclass" do
    admits_metaclass?(metaclass_of("Animal"), metaclass_of("Robot")).should be_false
  end

  it "admits a subclass metaclass for a superclass metaclass restriction only" do
    admits_metaclass?(metaclass_of("Animal"), metaclass_of("Dog")).should be_true
    admits_metaclass?(metaclass_of("Dog"), metaclass_of("Animal")).should be_false
  end

  it "admits a metaclass of a class that includes the restricted module" do
    admits_metaclass?(metaclass_of("Walkable"), metaclass_of("Robot")).should be_true
    admits_metaclass?(metaclass_of("Walkable"), metaclass_of("Dog")).should be_false
  end

  it "rejects a value where a metaclass is required" do
    admits_metaclass?(metaclass_of("Animal"), type_ref("Dog")).should be_false
  end

  it "admits a metaclass of a type variable on either side" do
    variable = Heucristic::Resolve::MetaRef.new(Heucristic::Resolve::TypeVar.new("T"))
    admits_metaclass?(metaclass_of("Animal"), variable).should be_true
    admits_metaclass?(variable, metaclass_of("Animal")).should be_true
  end

  it "admits a metaclass for Object, Value and Class but not Reference or another class" do
    dog = metaclass_of("Dog")
    admits_metaclass?(type_ref("Object"), dog).should be_true
    admits_metaclass?(type_ref("Value"), dog).should be_true
    admits_metaclass?(type_ref("Class"), dog).should be_true
    admits_metaclass?(type_ref("Reference"), dog).should be_false
    admits_metaclass?(type_ref("Animal"), dog).should be_false
  end
end

private def fillers_then_leaf(count : Int32) : String
  String.build do |io|
    count.times do |index|
      io << "module Outer\n  class Filler" << index << "\n"
      io << "    def size(x : Int32) : Int32\n      x\n    end\n  end\nend\n\n"
    end
    io << "class Leaf\n  def size : Int32\n    1\n  end\nend\n"
  end
end

private record WarmLookup,
  methods : Heucristic::Resolve::Methods,
  receiver : Heucristic::Resolve::Resolution,
  call : Heucristic::Resolve::Methods::CallShape

private def warm_lookup(fillers : Int32) : WarmLookup
  source = fillers_then_leaf(fillers)
  tree = Heucristic::Syntax.parse(source, "a.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  workspace.update(
    Heucristic::Index::Collector.collect(
      "a.cr", Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
    )
  )
  types = Heucristic::Resolve::Types.new(workspace)
  named = Heucristic::Syntax::Named.new(["Leaf"], false)
  leaf = types.resolve(named, Heucristic::Resolve::Scope::TOP)
  methods = Heucristic::Resolve::Methods.new(workspace, types)
  call = call_shape("size", 0, false)
  methods.lookup(leaf, call).map(&.qualified).should eq(["Leaf#size"])
  WarmLookup.new(methods, leaf, call)
end

describe "Heucristic::Resolve::Methods allocation" do
  it "allocates no more for a lookup in a workspace ten times the size" do
    small = warm_lookup(10)
    large = warm_lookup(100)
    assert_constant_allocation(small, large) do |warm|
      warm.methods.lookup(warm.receiver, warm.call)
    end
  end
end

private SUBCLASSES = {
  "/p/src/main.cr" => <<-CR,
    class Class
    end
    module Lent
      def make(a : Int32) : Nil
      end
    end
    module Shared
      def go(a : Int32) : Nil
      end
    end
    class Base
      def initialize(a : Int32) : Nil
      end
      def self.make : Nil
      end
      def go : Nil
      end
    end
    class Plain < Base
    end
    class Lender < Base
      extend Lent
      def initialize(a : Int32, b : Int32) : Nil
      end
    end
    class Sharer < Base
      include Shared
      def go(b : String) : Nil
      end
      def self.go : Nil
      end
      def make : Nil
      end
    end
    class Deep < Sharer
      def initialize(c : String) : Nil
      end
      def self.make(b : String) : Nil
      end
    end
    class Loose
    end
    class Looser < Loose
    end
    CR
  "/p/src/extra.cr" => <<-CR,
    class Plain
      def initialize(extra : Bool) : Nil
      end
      def self.make(extra : Bool) : Nil
      end
      def go(extra : Bool) : Nil
      end
    end
    CR
}

private def subclass_methods : Heucristic::Resolve::Methods
  workspace = Heucristic::Index::Workspace.new
  SUBCLASSES.each do |path, source|
    tree = Heucristic::Syntax.parse(source, path)
    raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

    text = Heucristic::Document::Text.new(source)
    workspace.update(Heucristic::Index::Collector.collect(path, text, tree, SPEC_CRYSTAL))
  end
  methods = Heucristic::Resolve::Methods.new(workspace, Heucristic::Resolve::Types.new(workspace))
  targets = {Heucristic::Index::MacroTarget::Main => Set{"/p/src/main.cr"}}
  methods.compiled(Heucristic::Resolve::Compiled.new(targets, Array(String).new))
  methods
end

private def described(defs : Array(Heucristic::Index::Def)) : Array(String)
  defs.map(&.identity).uniq!.sort!
end

describe Heucristic::Resolve::Methods, "searching several types at once" do
  {
    %w[Plain Lender Sharer Deep],
    %w[Plain Sharer],
    %w[Deep Lender],
    %w[Looser],
    %w[Loose Looser],
  }.each do |names|
    {"/p/src/main.cr", nil}.each do |caller_path|
      it "finds what each of #{names.join(", ")} has, called from #{caller_path || "nowhere"}" do
        methods = subclass_methods
        shared = methods.shared_levels(names.map { |name| public_type(name) })

        {"go", "make", "missing"}.each do |name|
          each_one = names.flat_map { |type| methods.named_on(type_ref(type), name, caller_path) }
          found = methods.named_in(shared, name, :instance, caller_path)
          described(found).should eq(described(each_one))

          each_class = names.flat_map do |type|
            methods.named_on(Heucristic::Resolve::MetaRef.new(type_ref(type)), name, caller_path)
          end
          found = methods.named_in(shared, name, :metaclass, caller_path)
          described(found).should eq(described(each_class))
        end

        built = names.flat_map do |type|
          methods.named_on(Heucristic::Resolve::MetaRef.new(type_ref(type)), "new", caller_path)
        end
        described(methods.constructors_of(shared, caller_path)).should eq(described(built))
      end
    end
  end
end

private def overloaded(count : Int32) : WarmLookup
  overloads = (0...count).map do |index|
    "class Node#{index}\nend\nclass Leaf\n  def format(node : Node#{index})\n  end\nend\n"
  end
  source = overloads.join
  tree = Heucristic::Syntax.parse(source, "a.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  workspace.update(
    Heucristic::Index::Collector.collect(
      "a.cr", Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
    )
  )
  types = Heucristic::Resolve::Types.new(workspace)
  leaf = types.resolve(
    Heucristic::Syntax::Named.new(["Leaf"], false), Heucristic::Resolve::Scope::TOP
  )
  open = Heucristic::Resolve::TypeVar.new("T")
  call = call_shape("format", 1, false, [open] of Heucristic::Resolve::Resolution)
  methods = Heucristic::Resolve::Methods.new(workspace, types)
  methods.lookup(leaf, call).size.should eq(count)
  WarmLookup.new(methods, leaf, call)
end

describe "Heucristic::Resolve::Methods allocation with an argument whose type is a type variable" do
  it "grows no faster than the number of overloads" do
    few = overloaded(10)
    many = overloaded(80)
    spent = allocations { many.methods.lookup(many.receiver, many.call) }
    spent.should be < allocations { few.methods.lookup(few.receiver, few.call) } * 12
  end
end

private record Written, path : String, source : String

private def index(workspace : Heucristic::Index::Workspace, file : Written) : Nil
  tree = Heucristic::Syntax.parse(file.source, file.path)
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  text = Heucristic::Document::Text.new(file.source)
  workspace.update(Heucristic::Index::Collector.collect(file.path, text, tree, SPEC_CRYSTAL))
end

describe Heucristic::Resolve::Methods, "#includers_of" do
  it "finds a type that starts including the module after an edit" do
    workspace = Heucristic::Index::Workspace.new
    first = "module Shared\nend\nclass First\n  include Shared\nend\n"
    index(workspace, Written.new("a.cr", first))
    types = Heucristic::Resolve::Types.new(workspace)
    methods = Heucristic::Resolve::Methods.new(workspace, types)
    shared = Heucristic::Index::Public.new("Shared")
    methods.includers_of(shared).map(&.to_s).should eq(["First"])

    index(workspace, Written.new("b.cr", "class Second\n  include Shared\nend\n"))
    types.invalidate
    methods.invalidate
    methods.includers_of(shared).map(&.to_s).sort!.should eq(["First", "Second"])
  end

  it "keeps apart the private modules of one name in two files" do
    workspace = Heucristic::Index::Workspace.new
    {"a", "b"}.each do |name|
      source = "private module Shared\nend\nclass In#{name.upcase}\n  include Shared\nend\n"
      index(workspace, Written.new("#{name}.cr", source))
    end
    methods = Heucristic::Resolve::Methods.new(workspace, Heucristic::Resolve::Types.new(workspace))
    shared = Heucristic::Index::FilePrivate.new("Shared", "b.cr")
    methods.includers_of(shared).map(&.to_s).should eq(["InB"])
  end
end
