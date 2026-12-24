require "../../spec_helper"

private def index(source : String) : Heucristic::Index::File
  tree = Heucristic::Syntax.parse(source, "a.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  Heucristic::Index::Collector.collect(
    "a.cr", Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
  )
end

describe Heucristic::Index::Collector do
  it "records defs with their owner, receiver and signature" do
    file = index(<<-CR)
      module Outer
        class Inner
          def self.build(count : Int32) : Inner
          end

          private def run(*args, key : String = "k", &block : Int32 -> Nil) : Nil
          end
        end
      end

      def top
      end
      CR

    file.defs.map(&.qualified).should eq(["Outer::Inner.build", "Outer::Inner#run", "top"])
    file.defs[0].signature.should eq("def self.build(count : Int32) : Inner")
    file.defs[1].signature.should eq(
      %(def run(*args, key : String = "k", &block : Int32 -> Nil) : Nil)
    )
    file.defs[2].signature.should eq("def top")
  end

  it "keeps the nilable shorthand and external parameter names" do
    file = index("def load(from path : String, limit : Int32? = nil) : File?\nend\n")
    file.defs[0].signature.should eq("def load(from path : String, limit : Int32? = nil) : File?")
    file.defs[0].return_type.should eq(
      Heucristic::Syntax::Nilable.new(Heucristic::Syntax::Named.new(["File"], false))
    )
  end

  it "records the name span in zero based utf16 coordinates" do
    file = index("class A\n  def go\n  end\nend\n")
    file.defs[0].name_span.should eq(Heucristic::Document::Span.new(1, 6, 1, 8))
  end
end

describe Heucristic::Index::Arity do
  it "accepts counts within the required and optional range" do
    arity = Heucristic::Index::Arity.new(1, 1, false)
    arity.accepts?(0).should be_false
    arity.accepts?(1).should be_true
    arity.accepts?(2).should be_true
    arity.accepts?(3).should be_false
  end

  it "accepts any count at or above required with a splat" do
    Heucristic::Index::Arity.new(1, 0, true).accepts?(9).should be_true
  end
end

describe Heucristic::Index::Collector, "namespaces" do
  source = <<-CR
    module Outer
      abstract class Base(T) < Reference
        include Comparable(Base(T))
        extend Enumerable(T)

        @items : Array(T)

        def initialize
          @count : Int32 = 0
        end
      end

      struct Point
      end

      enum Colour : UInt8
        Red
      end

      alias Pair = Tuple(Int32, Int32)
    end

    lib LibC
    end

    class Outer::Base(T)
    end

    class ::Global
    end
    CR

  it "records every namespace with its lexically qualified name" do
    file = index(source)
    file.namespaces.map(&.name).should eq(
      ["Outer", "Outer::Base", "Outer::Point", "Outer::Colour", "LibC", "Outer::Base", "Global"]
    )
  end

  it "keeps a reopened class as a second entry" do
    file = index(source)
    classes = file.namespaces.select(Heucristic::Index::ClassNamespace)
    classes.count(&.name.==("Outer::Base")).should eq(2)
  end

  it "records class details" do
    base = index(source).namespaces.select(Heucristic::Index::ClassNamespace).first
    base.abstract_type.should be_true
    base.kind.class?.should be_true
    base.type_vars.should eq(["T"])
    base.superclass.to_s.should eq("Reference")
  end

  it "records a struct and an enum base type" do
    namespaces = index(source).namespaces
    point = namespaces.select(Heucristic::Index::ClassNamespace).find!(&.name.==("Outer::Point"))
    point.kind.struct?.should be_true
    namespaces.select(Heucristic::Index::EnumNamespace).first.base_type.to_s.should eq("UInt8")
  end

  it "records includes and extends against their owner" do
    mixins = index(source).mixins
    mixins.map { |mixin| {mixin.owner.to_s, mixin.kind, mixin.target.to_s} }.should eq([
      {"Outer::Base", Heucristic::Index::MixinKind::Include, "Comparable(Base(T))"},
      {"Outer::Base", Heucristic::Index::MixinKind::Extend, "Enumerable(T)"},
    ])
  end

  it "records instance variable declarations from the body and from initialize" do
    ivars = index(source).instance_vars
    ivars.map { |ivar| {ivar.owner.to_s, ivar.name, ivar.type.to_s} }.should eq([
      {"Outer::Base", "@items", "Array(T)"},
      {"Outer::Base", "@count", "Int32"},
    ])
  end

  it "records aliases" do
    aliases = index(source).aliases
    aliases.map { |entry| {entry.name, entry.target.to_s} }.should eq(
      [{"Outer::Pair", "Tuple(Int32, Int32)"}]
    )
  end

  it "attributes defs to the qualified owner" do
    index(source).defs.map(&.qualified).should eq(["Outer::Base#initialize", "Outer::Colour#red?"])
  end
end

describe Heucristic::Index::Collector, "qualified declaration names" do
  it "resolves a qualified name's head to the enclosing namespace it names" do
    source = <<-CR
      class Process
        struct Process::Result
        end

        module Outer
          class Process::Status
          end

          class Wire::Client
          end
        end
      end
      CR
    index(source).namespaces.map(&.name).should eq(
      ["Process", "Process::Result", "Process::Outer", "Process::Status",
       "Process::Outer::Wire::Client"]
    )
  end
end

describe Heucristic::Index::Collector, "record" do
  source = <<-CR
    module M
      record Point, x : Int32, label : String = "p", y = 1 do
        def sum : Int32
          x + y
        end
      end
    end
    CR

  it "indexes a record as a struct namespace" do
    point = index(source).namespaces.select(Heucristic::Index::ClassNamespace).first
    point.name.should eq("M::Point")
    point.kind.struct?.should be_true
  end

  it "indexes typed fields as instance variables and getters" do
    file = index(source)
    file.instance_vars.map { |ivar| {ivar.name, ivar.type.to_s} }.should eq(
      [{"@x", "Int32"}, {"@label", "String"}]
    )
    getters = file.defs.select(&.parameters.empty?).map do |entry|
      {entry.qualified, entry.return_type.to_s}
    end
    getters.should eq(
      [
        {"M::Point#x", "Int32"}, {"M::Point#label", "String"}, {"M::Point#clone", "self"},
        {"M::Point#sum", "Int32"},
      ]
    )
  end

  it "leaves an untyped field out of the index" do
    index(source).instance_vars.map(&.name).should_not contain("@y")
  end
end

describe Heucristic::Index::Collector, "instance variables from parameters" do
  it "declares an ivar from a typed @-parameter and records an untyped one as unsupported" do
    file = index("class C\n  def initialize(@a : Int32, @b, c : String) : Nil\n  end\nend\n")
    typed = file.instance_vars.map { |ivar| {ivar.name, ivar.type.is_a?(Heucristic::Syntax::Type)} }
    typed.should eq([{"@a", true}, {"@b", false}])
  end
end

describe Heucristic::Index::Collector, "instance variables from assignments" do
  source = <<-CR
    class Session
      def initialize : Nil
        @store = Document::Store.new
        @trees = Hash(String, Crystal::ASTNode).new
        @names = [] of String
        @lookup = {} of String => Int32
        @count = 0
        @label = "x"
        @flag = true
        @maybe = nil
        @kind = Kind
        @narrowed = thing.as(String)
        @optional = thing.as?(String)
        @computed = build
        @declared : Int32 = 1
      end
    end
    CR

  it "types an ivar from an evident right hand side, and keeps a call result as a site" do
    file = index(source)
    typed = file.instance_vars.map do |ivar|
      type = ivar.type
      text = type.is_a?(Heucristic::Syntax::TypeReader::Unsupported) ? "?#{type.source}" : type.to_s
      {ivar.name, text, ivar.origin}
    end
    typed.should eq([
      {"@store", "Document::Store", Heucristic::Index::Origin::Assigned},
      {"@trees", "Hash(String, Crystal::ASTNode)", Heucristic::Index::Origin::Assigned},
      {"@names", "::Array(String)", Heucristic::Index::Origin::Assigned},
      {"@lookup", "::Hash(String, Int32)", Heucristic::Index::Origin::Assigned},
      {"@count", "::Int32", Heucristic::Index::Origin::Assigned},
      {"@label", "::String", Heucristic::Index::Origin::Assigned},
      {"@flag", "::Bool", Heucristic::Index::Origin::Assigned},
      {"@maybe", "::Nil", Heucristic::Index::Origin::Assigned},
      {"@kind", "?Kind", Heucristic::Index::Origin::Assigned},
      {"@narrowed", "String", Heucristic::Index::Origin::Assigned},
      {"@optional", "String?", Heucristic::Index::Origin::Assigned},
      {"@computed", "?build", Heucristic::Index::Origin::Assigned},
      {"@declared", "Int32", Heucristic::Index::Origin::Declared},
    ])
  end
end

describe Heucristic::Index::Collector, "constants" do
  it "records constants with their qualified name and evident type" do
    file = index("module Fibers\n  WORKERS = 4\n  NAME = compute\nend\nTOP = \"t\"\n")
    recorded = file.constants.map { |constant| {constant.name, constant.value, constant.type.to_s} }
    recorded.should eq([
      {"Fibers::WORKERS", "4", "::Int32"},
      {"Fibers::NAME", "compute", "Heucristic::Index::Evident::NotEvident()"},
      {"TOP", "\"t\"", "::String"},
    ])
  end
end

describe Heucristic::Index::Collector, "enum members" do
  it "declares a predicate def per member" do
    file = index("enum Receiver\n  Instance\n  Metaclass\n  BlinkFast\nend\n")
    predicates = file.defs.map { |entry| {entry.qualified, entry.signature} }
    predicates.should eq([
      {"Receiver#instance?", "def instance? : ::Bool"},
      {"Receiver#metaclass?", "def metaclass? : ::Bool"},
      {"Receiver#blink_fast?", "def blink_fast? : ::Bool"},
    ])
  end

  it "records each member as a constant typed as the enum" do
    file = index("module M\n  enum Kind\n    Splat\n    Block = 4\n  end\nend\n")
    recorded = file.constants.map do |constant|
      {constant.name, constant.value.to_s, constant.type.to_s}
    end
    recorded.should eq([
      {"M::Kind::Splat", "Heucristic::Index::Constant::ImplicitValue()", "M::Kind"},
      {"M::Kind::Block", "4", "M::Kind"},
    ])
  end
end

describe Heucristic::Index::Collector, "accessor macros" do
  source = <<-CR
    class Node
      getter args : Array(Int32)
      getter? done : Bool
      property name : String = "n"
      setter count : Int32
      getter label
      getter :sym
      class_getter registry : Hash(String, Int32)
      property size = 3

      record Pair, a : Int32 do
        def self.zero : Pair
        end
      end
    end
    CR

  it "declares reader and writer defs with the field type" do
    file = index(source)
    defs = file.defs.map { |entry| {entry.qualified, entry.signature} }
    defs.should contain({"Node#args", "def args : Array(Int32)"})
    defs.should contain({"Node#done?", "def done? : Bool"})
    defs.should contain({"Node#name", "def name : String"})
    defs.should contain({"Node#name=", "def name=(value : String) : String"})
    defs.should contain({"Node#count=", "def count=(value : Int32) : Int32"})
    defs.should contain({"Node#label", "def label"})
    defs.should contain({"Node#sym", "def sym"})
    defs.should contain({"Node.registry", "def self.registry : Hash(String, Int32)"})
    defs.should contain({"Node#size", "def size : ::Int32"})
    defs.should contain({"Node::Pair.zero", "def self.zero : Pair"})
  end

  it "declares the backing instance variable for typed instance accessors" do
    ivars = index(source).instance_vars.map { |ivar| {ivar.name, ivar.type.to_s} }
    ivars.should contain({"@args", "Array(Int32)"})
    ivars.should contain({"@name", "String"})
    ivars.map(&.[0]).should_not contain("@registry")
  end
end

describe Heucristic::Index::Collector, "delegate" do
  it "declares a forwarding def per delegated name" do
    source = <<-CR
      class Config
        delegate :token, :save!, to: current
        delegate name, to: @inner
      end
      CR
    file = index(source)
    forwards = file.defs.map { |entry| {entry.qualified, entry.forwards_to.to_s} }
    forwards.should eq([
      {"Config#token", "current"}, {"Config#save!", "current"}, {"Config#name", "@inner"},
    ])
  end
end

describe Heucristic::Index::Collector, "explicit receivers" do
  it "files a def with a type receiver under that type" do
    source = <<-CR
      def Object.from_yaml(source : String) : self
      end

      module M
        def Codec.parse : Nil
        end
      end
      CR
    file = index(source)
    file.defs.map(&.qualified).should eq(["Object.from_yaml", "M::Codec.parse"])
  end
end

describe Heucristic::Index::Collector, "macro regions" do
  source = <<-CR
    class File
      {% begin %}
        def self.read(
          name : String,
          {% if compare_versions(Crystal::VERSION, "1.5.0") >= 0 %} @[Deprecated] {% end %}
          blocking = nil
        ) : String
        end
      {% end %}

      {% if flag?(:win32) %}
        def self.windows_only : Nil
        end
      {% else %}
        def self.elsewhere : Nil
        end
      {% end %}

      {% unless flag?(:win32) %}
        def self.posix : Nil
        end
      {% end %}

      {% if flag?(:mystery) %}
        def self.undecidable : Nil
        end
      {% end %}
    end
    CR

  it "collects defs from macro regions whose conditions it can decide for this host" do
    names = index(source).defs.map(&.qualified)
    names.should contain("File.read")
    names.should contain("File.elsewhere")
    names.should contain("File.posix")
    names.should_not contain("File.windows_only")
    names.should_not contain("File.undecidable")
  end

  it "keeps absolute locations for defs inside macro regions" do
    read = index(source).defs.find!(&.name.==("read"))
    read.name_span.start_line.should eq(2)
    read.signature.should eq("def self.read(name : String, blocking = nil) : String")
  end
end

describe Heucristic::Index::Collector, "macros and mixins" do
  it "indexes macro definitions by name and owner without descending into their bodies" do
    file = index(<<-CR)
      macro shout(text)
        puts {{text}}.upcase
      end

      class Wrapper
        macro wrap(name)
          def {{name}}; end
        end

        forward_missing_to @inner
      end
      CR
    owners = file.macros.map do |entry|
      owner = entry.owner
      {entry.name, owner.is_a?(Heucristic::Index::Identity) ? owner.name : "top-level"}
    end
    owners.should eq([{"shout", "top-level"}, {"wrap", "Wrapper"}, {"method_missing", "Wrapper"}])
    file.defs.map { |entry| {entry.qualified, entry.forwards_to.to_s} }.should eq(
      [{"Wrapper#method_missing", "@inner"}]
    )
  end

  it "tells declaring macro bodies from expression-only ones" do
    file = index(<<-CR)
      macro shout(text)
        puts {{text}}.upcase
      end

      macro getter_for(name)
        def {{name}}; end
      end

      macro stamp
        @stamped = true
      end

      macro derive(type)
        {{ type.id }}
      end
      CR
    effects = file.macros.map { |entry| {entry.name, entry.effect} }
    effects.should eq([
      {"shout", Heucristic::Index::MacroEffect::Expression},
      {"getter_for", Heucristic::Index::MacroEffect::Declaring},
      {"stamp", Heucristic::Index::MacroEffect::Declaring},
      {"derive", Heucristic::Index::MacroEffect::Declaring},
    ])
    file.macros.map(&.arity.accepts?(1)).should eq([true, true, false, true])
  end

  it "treats a call as a macro only when a macro of that name accepts its argument count" do
    file = index(<<-CR)
      macro launch(call, *, name = nil)
        {{ call }}
      end

      def launch(&block)
      end
      CR
    workspace = Heucristic::Index::Workspace.new
    workspace.update(file)
    block_form = Crystal::Call.new(nil, "launch", block: Crystal::Block.new)
    call_form = Crystal::Call.new(nil, "launch", [Crystal::Var.new("x")] of Crystal::ASTNode)
    Heucristic::Index::MacroCall.like?(block_form, workspace).should be_false
    Heucristic::Index::MacroCall.like?(call_form, workspace).should be_true
  end

  it "tells macros that splice their block back from ones that rewrite it" do
    file = index(<<-CR)
      macro wrap(&block)
        {{ block.body }}
      end

      macro yielding
        {{ yield }}
      end

      macro pick(&block)
        {{ block.body.expressions[0] }}
      end

      macro wrap_in_class(&block)
        class Wrapped
          {{ block.body }}
        end
      end
      CR
    file.macros.map { |entry| {entry.name, entry.block_use.to_s} }.should eq([
      {"wrap", "Spliced"}, {"yielding", "Spliced"}, {"pick", "Rewritten"},
      {"wrap_in_class", "Wrapped"},
    ])
  end

  {
    {"a class with a computed name", "class {{ name.id }}\n{{ yield }}\nend", "Wrapped"},
    {"a class after other members", <<-CR, "Wrapped"},
      class {{ name.id }}
        {% for field in fields %}
          getter {{ field }} : Int32
        {% end %}

        def label : String
          return "class" if one? # end
          value = if two? then 1 else 2 end
          self.class.name
        end

        {{ yield }}
      end
      CR
    {"a module, through a block argument", "module Inner\n{{ block.body }}\nend", "Wrapped"},
    {"a class, yielding a value", "class Inner\n{{ yield 1 }}\nend", "Wrapped"},
    {"a class, statement by statement", <<-CR, "Wrapped"},
      class Inner
        {% for statement in block.body.expressions %}
          {{ statement }}
        {% end %}
      end
      CR
    {"an abstract class with an abstract def", <<-CR, "Wrapped"},
      abstract class Inner
        abstract def label : String

        {{ yield }}
      end
      CR
    {"after an abstract class with an abstract def", <<-CR, "Rewritten"},
      abstract class Inner
        abstract def label : String
      end
      {{ yield }}
      CR
    {"after a class with a trailing if", <<-CR, "Rewritten"},
      class Inner
        def label : String?
          return "a" if one?
        end
      end
      {{ yield }}
      CR
    {"after a class with an expression before a trailing if", <<-CR, "Rewritten"},
      class Inner
        def label : String?
          {{ name }} if one?
        end
      end
      {{ yield }}
      CR
    {"after a class with a stray brace", <<-CR, "Rewritten"},
      class Inner
        OPEN = '{'
      end
      {{ yield }}
      CR
    {"a class, after a string and a comment that say end", <<-CR, "Wrapped"},
      class Inner
        LAST = "the end" # the end
        {{ yield }}
      end
      CR
    {"a class, after strings around a macro expression", <<-CR, "Wrapped"},
      LABEL = "a {{ name }}"
      class Inner
        OTHER = "b {{ name }}"
        {{ yield }}
      end
      CR
    {"after a class that has ended", "class Inner\nend\n{{ yield }}", "Rewritten"},
    {"inside a def", "def inner\n{{ yield }}\nend", "Rewritten"},
    {"behind a flag", "{% if flag?(:linux) %}\n{{ yield }}\n{% end %}", "Rewritten"},
    {"after a local it sets", "target = arguments.target\n{{ yield }}", "Rewritten"},
    {"inside the block of a call", "callable(1) do\n{{ yield }}\nend", "Rewritten"},
    {"after a comparison", "puts name == 1\n{{ yield }}", "Spliced"},
  }.each do |situation, body, use|
    it "tells how a macro uses its block: #{situation}" do
      file = index("macro shape(name = nil, fields = nil, &block)\n#{body}\nend\n")
      file.macros.map(&.block_use.to_s).should eq([use])
    end
  end

  {
    {"a do block", "other(name) do\n{{ yield }}\nend", %w[other]},
    {"a do block after an expression", "other({{ name }}) do\n{{ yield }}\nend", %w[other]},
    {"a do block on a type's macro", "Some::Type.other do\n{{ yield }}\nend", %w[other]},
    {"a do block on a value", "router.other {{ name }} do\n{{ yield }}\nend", %w[other]},
    {"a brace block", "other { {{ yield }} }", %w[other]},
    {"nested blocks", "outer do\ninner(1) do\n{{ yield }}\nend\nend", %w[outer inner]},
    {"the block itself", "other({{ name }}) {{ block }}", %w[other]},
    {"the block after another call", "first {{ name }}\nother {{ block }}", %w[other]},
    {"nothing, after a block that has ended", "other do\nend\n{{ yield }}", Array(String).new},
    {"nothing, after a brace block that has ended", "other { 1 }\n{{ yield }}", Array(String).new},
    {"nothing, at the top", "{{ yield }}", Array(String).new},
  }.each do |situation, body, names|
    it "records which calls a macro passes its block to: #{situation}" do
      file = index("macro shape(name = nil, &block)\n#{body}\nend\n")
      file.macros.map(&.passes_to.to_a).should eq([names])
    end
  end

  it "reads a local set in a macro branch of a method as a local" do
    branch = "{% if true %}\n  count = 1\n  @count = count\n{% end %}"
    file = index("class Tally\n  def fill\n    #{branch}\n  end\nend\n")
    file.instance_vars.map(&.expression.class).should eq([Crystal::Var])
  end

  it "changes its fingerprint when a macro starts wrapping its block" do
    splicing = index("macro shape\n  {{ yield }}\nend\n")
    wrapping = index("macro shape\n  class Inner\n    {{ yield }}\n  end\nend\n")
    wrapping.fingerprint.should_not eq(splicing.fingerprint)
  end

  it "changes its fingerprint when a macro passes its block to another macro" do
    first = index("macro shape\n  one do\n    {{ yield }}\n  end\nend\n")
    second = index("macro shape\n  two do\n    {{ yield }}\n  end\nend\n")
    second.fingerprint.should_not eq(first.fingerprint)
  end

  it "tells a block apart from one its macro hands to a macro that wraps it" do
    file = index(<<-CR)
      macro wrapping(&block)
        class Inner
          {{ block.body }}
        end
      end

      macro passing
        wrapping do
          {{ yield }}
        end
      end

      macro plain
        {{ yield }}
      end
      CR
    workspace = Heucristic::Index::Workspace.new
    workspace.update(file)
    spliced = %w[passing plain].map do |name|
      call = Crystal::Call.new(nil, name, block: Crystal::Block.new)
      Heucristic::Index::MacroCall.splices_block?(call, workspace)
    end
    spliced.should eq([false, true])
  end

  it "changes its fingerprint when a type moves into a macro's block" do
    outside = index("class Inner\nend\nshape do\nend\n")
    inside = index("shape do\n  class Inner\n  end\nend\n")
    inside.fingerprint.should_not eq(outside.fingerprint)
  end

  it "changes its fingerprint when a block goes to another macro" do
    first = index("shape do\n  class Inner\n  end\nend\n")
    second = index("other do\n  class Inner\n  end\nend\n")
    second.fingerprint.should_not eq(first.fingerprint)
  end

  it "records a top-level include with a top-level owner" do
    file = index("include Spec::Methods\n")
    file.mixins.size.should eq(1)
    file.mixins[0].owner.should be_a(Heucristic::Index::TopLevel)
    file.mixins[0].kind.include?.should be_true
  end

  it "synthesizes clone and copy_with for records" do
    file = index("record Pair, left : Int32, right : Int32\n")
    copies = file.defs.select(&.name.in?("clone", "copy_with"))
    copies.map(&.signature).should eq(["def clone : self", "def copy_with(**changes) : self"])
  end
end

describe Heucristic::Index::Collector, "nil-asserting accessor macros" do
  source = <<-CR
    class Node
      getter! parent : Node
      property! owner : String
      class_getter! root : Node
    end
    CR

  it "declares a nilable query reader and an asserting reader, as the stdlib macro does" do
    defs = index(source).defs.map { |entry| {entry.qualified, entry.signature} }
    defs.should eq([
      {"Node#parent?", "def parent? : Node?"},
      {"Node#parent", "def parent : Node"},
      {"Node#owner?", "def owner? : String?"},
      {"Node#owner", "def owner : String"},
      {"Node#owner=", "def owner=(value : String) : String"},
      {"Node.root?", "def self.root? : Node?"},
      {"Node.root", "def self.root : Node"},
    ])
  end

  it "declares the backing ivar as nilable" do
    ivars = index(source).instance_vars.map { |entry| {entry.name, entry.type.to_s} }
    ivars.should eq([{"@parent", "Node?"}, {"@owner", "String?"}, {"@@root", "Node?"}])
  end
end

describe Heucristic::Index::Collector, "lazy accessor macros" do
  it "declares the ivar behind a getter with a block as nilable and its reader as the type" do
    file = index("class Node\n  getter cache : String do\n    \"x\"\n  end\nend\n")
    ivars = file.instance_vars.map { |entry| {entry.name, entry.type.to_s} }
    ivars.should eq([{"@cache", "String?"}])
    file.defs.map(&.signature).should eq(["def cache : String"])
  end

  it "records what the block of an untyped accessor assigns, in a method" do
    source = "class Node\n  property(data) { {} of String => Int32 }\n  getter?(on) { 1 }\n  " \
             "class_getter(all) { other }\n  setter(only) { 1 }\nend\n"
    file = index(source)
    file.defs.compact_map(&.reads).map(&.asserted).should eq([true, true])
    recorded = file.instance_vars
    recorded.map(&.name).should eq(["@data", "@on", "@@all"])
    recorded.first(2).map(&.type.to_s).should eq(["::Hash(String, Int32)", "::Int32"])
    recorded.none?(&.never_nil?).should be_true
  end
end

describe Heucristic::Index::Collector, "generic records" do
  it "indexes a record that inherits as a struct with that superclass" do
    file = index("record Plain < Box, size : Int32\nrecord Full(T) < Box(T), value : T\n")
    file.namespaces.select(Heucristic::Index::ClassNamespace).map do |entry|
      {entry.identity.to_s, entry.type_vars, entry.superclass.to_s}
    end.should eq([{"Plain", Array(String).new, "Box"}, {"Full", ["T"], "Box(T)"}])
    file.defs.map(&.name).should contain("value")
  end

  it "indexes a generic record as a generic struct owning its fields and block defs" do
    source = <<-CR
      module GraphQL
        record Envelope(T), data : T, errors : Array(String) do
          def failed? : Bool
          end
        end
      end
      CR
    file = index(source)
    variables = file.namespaces.compact_map do |entry|
      next unless entry.is_a?(Heucristic::Index::ClassNamespace)

      entry.type_vars if entry.name == "GraphQL::Envelope"
    end
    variables.should eq([["T"]])
    owners = file.defs.map { |entry| {entry.qualified, entry.signature} }
    owners.should contain({"GraphQL::Envelope#data", "def data : T"})
    owners.should contain({"GraphQL::Envelope#failed?", "def failed? : Bool"})
  end
end

describe Heucristic::Index::Collector, "file-private identity" do
  source = <<-CR
    private class Foo
      def a : Int32
        1
      end

      class Inner
        def b : Int32
          1
        end
      end

      @x : Int32 = 1
    end

    class Foo
      def c : Int32
        1
      end
    end

    class Foo::Nested
      def d : Int32
        1
      end
    end

    private alias Al = Foo
    private LIMIT = 1
    class Plain
      def e : Int32
        1
      end
    end
    CR

  it "tags a private declaration, what it nests and a path headed by it as file-private" do
    file = index(source)
    file.namespaces.map { |entry| {entry.name, entry.identity.private?} }.should eq([
      {"Foo", true}, {"Foo::Inner", true}, {"Foo", false}, {"Foo::Nested", true},
      {"Plain", false},
    ])
    file.aliases.map { |entry| {entry.name, entry.identity.private?} }.should eq([{"Al", true}])
    file.constants.map { |entry| {entry.name, entry.identity.private?} }.should eq(
      [{"LIMIT", true}]
    )
  end

  it "keys defs and instance variables by the identity of their owner" do
    file = index(source)
    owners = file.defs.map { |entry| {entry.name, entry.owner.to_s, private_owner?(entry.owner)} }
    owners.should eq([
      {"a", "Foo", true}, {"b", "Foo::Inner", true}, {"c", "Foo", false},
      {"d", "Foo::Nested", true}, {"e", "Plain", false},
    ])
    file.instance_vars.map(&.owner.private?).should eq([true])
  end

  it "does not tag a private type nested in a public one as file-private" do
    file = index("class Outer\n  private class Hidden\n  end\nend\n")
    file.namespaces.map { |entry| {entry.name, entry.identity.private?} }.should eq(
      [{"Outer", false}, {"Outer::Hidden", false}]
    )
  end

  it "records the file a private identity belongs to" do
    entry = index(source).namespaces[0]
    entry.identity.should eq(Heucristic::Index::FilePrivate.new("Foo", "a.cr"))
  end
end

private def private_owner?(owner : Heucristic::Index::Owner) : Bool
  case owner
  in Heucristic::Index::Identity then owner.private?
  in Heucristic::Index::TopLevel then false
  end
end

describe Heucristic::Index::Collector, "instance variable name spans" do
  it "covers the written name for every kind of instance variable entry" do
    source = <<-CR
      class Box
        @declared : Int32? = nil
        getter made : String

        def initialize(@param : Int32, plain : String, &on_selected : Int32 -> Nil)
          @plain = plain
          @on_selected = on_selected
          @assigned = [] of Int32
        end

        def reset
          @late = 1
        end
      end
      CR
    lines = source.lines
    covered = index(source).instance_vars.map do |ivar|
      span = ivar.name_span
      lines[span.start_line.to_i][span.start_character.to_i...span.end_character.to_i]
    end
    covered.should eq(%w[@declared made @param @plain @on_selected @assigned @late])
  end
end

describe Heucristic::Index::Collector, "lib declaration name spans" do
  it "covers the name, not the keyword, of every declaration inside a lib" do
    source = <<-CR
      lib Native
        struct Event
          len : UInt32
        end

        union Wide
          a : Int32
        end

        enum Mode
          Fast
        end

        alias Count = Int32
        type Handle = Int32
        fun poll(fd : Int32) : Int32
      end
      CR
    lines = source.lines
    file = index(source)
    polls = file.defs.select(&.name.==("poll"))
    spans = file.namespaces.map(&.name_span) + file.aliases.map(&.name_span)
    spans += polls.map(&.name_span)
    covered = spans.map do |span|
      lines[span.start_line.to_i][span.start_character.to_i...span.end_character.to_i]
    end
    covered.sort.should eq(%w[Count Event Handle Mode Native Wide poll])
  end
end

describe Heucristic::Index::Collector, "where an instance variable is assigned" do
  it "keeps the method only when the assigned expression reads a variable from it" do
    file = index(<<-CR)
      class Box
        @top = 1

        def initialize(size : Int32)
          @fixed = 0
          @sized = size
        end

        def grow
          @grown ||= 1
          @left, @right = 1, 'c'
        end
      end
      CR
    places = file.instance_vars.to_h do |entry|
      {entry.name, entry.assigned_in.class.name.split("::").last}
    end
    places.should eq({
      "@top" => "AtTypeLevel", "@fixed" => "InInitialize", "@sized" => "ReadsMethod",
      "@grown" => "InMethod", "@left" => "InMethod", "@right" => "InMethod",
    })
    file.instance_vars.select(&.never_nil?).map(&.name).should eq(["@top", "@fixed", "@sized"])
  end
end
