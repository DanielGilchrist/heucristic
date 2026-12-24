require "../../spec_helper"

private PRELUDE = <<-CR
  class Object
  end

  class Reference < Object
  end

  class String
    def size : Int32
    end
  end

  struct Int32
  end

  struct Bool
  end

  CR

private def codes(source : String) : Array(String)
  found(source).map(&.rule.to_s.underscore)
end

private def found(source : String) : Array(Heucristic::Check::Finding)
  path = "/project/a.cr"
  full = PRELUDE + source
  text = Heucristic::Document::Text.new(full)
  tree = Heucristic::Syntax.parse(full, path)
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  workspace.update(Heucristic::Index::Collector.collect(path, text, tree, SPEC_CRYSTAL))
  types = Heucristic::Resolve::Types.new(workspace)
  methods = Heucristic::Resolve::Methods.new(workspace, types)
  receiver = Heucristic::Resolve::Receiver.new(
    workspace, Heucristic::Index::Shims.new, types, methods
  )
  settled = Heucristic::Check::Settled.new(
    workspace, types, methods.descendants, true, Set(String).new, Set{path}, "/project",
    Array(String).new
  )
  calls = Heucristic::Check::Calls.new(
    Heucristic::Check::Environment.new(workspace, types, methods, receiver, settled, "/project")
  )
  sites = Heucristic::Index::Sites.of(path, text, tree, SPEC_CRYSTAL)
  workspace.update_sites(sites)
  calls.run(sites).findings
end

private def codes_across(files : Hash(String, String), path : String) : Array(String)
  workspace = Heucristic::Index::Workspace.new
  parsed = Hash(String, {Heucristic::Document::Text, Crystal::ASTNode}).new
  files.each do |name, source|
    full = PRELUDE + source
    text = Heucristic::Document::Text.new(full)
    tree = Heucristic::Syntax.parse(full, name)
    raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

    parsed[name] = {text, tree}
    workspace.update(Heucristic::Index::Collector.collect(name, text, tree, SPEC_CRYSTAL))
  end
  types = Heucristic::Resolve::Types.new(workspace)
  methods = Heucristic::Resolve::Methods.new(workspace, types)
  receiver = Heucristic::Resolve::Receiver.new(
    workspace, Heucristic::Index::Shims.new, types, methods
  )
  settled = Heucristic::Check::Settled.new(
    workspace, types, methods.descendants, true, Set(String).new, files.keys.to_set, "/project",
    Array(String).new
  )
  calls = Heucristic::Check::Calls.new(
    Heucristic::Check::Environment.new(workspace, types, methods, receiver, settled, "/project")
  )
  text, tree = parsed[path]
  sites = Heucristic::Index::Sites.of(path, text, tree, SPEC_CRYSTAL)
  parsed.each do |name, (its_text, its_tree)|
    next unless name.starts_with?("/project/")

    workspace.update_sites(Heucristic::Index::Sites.of(name, its_text, its_tree, SPEC_CRYSTAL))
  end
  calls.run(sites).findings.map(&.rule.to_s.underscore)
end

describe Heucristic::Check::Calls, "file-private types" do
  files = {
    "/project/a.cr" => <<-CR,
      private class Foo
        def only_a : Int32
          1
        end
      end

      def in_a
        Foo.new.only_a
        Foo.new.only_b
      end
      CR
    "/project/b.cr" => <<-CR,
      class Foo
        def only_b : Int32
          1
        end
      end

      def in_b
        Foo.new.only_b
        Foo.new.only_a
      end
      CR
  }

  it "accepts a delegated method with and without a block (crystal run: compiles)" do
    codes(<<-CR).should be_empty
      macro delegate(*methods, to object)
      end

      class Inner
        def each(& : Int32 ->) : Nil
        end

        def size : Int32
          1
        end
      end

      class Outer
        @inner : Inner = Inner.new
        delegate :each, :size, to: @inner
      end

      class Run
        def go(outer : Outer) : Nil
          outer.each { |value| value }
          outer.size
        end
      end
      CR
  end

  it "accepts an argument in a branch the compiler never types (crystal run: compiles)" do
    codes(<<-CR).should be_empty
      module Named
      end

      class Alone
      end

      class Run
        def takes(text : String) : Int32
          1
        end

        def go(value : Alone) : Nil
          takes(value) if value.is_a?(Named)
        end
      end
      CR
  end

  it "flags a method only another file's same-named type defines" do
    codes_across(files, "/project/a.cr").should eq(["undefined_method"])
  end

  it "does not let a public type see the methods of a private type of the same name" do
    codes_across(files, "/project/b.cr").should eq(["undefined_method"])
  end
end

describe Heucristic::Check::Calls, "macro precedence" do
  it "lets a macro that accepts the call beat a def of the same class" do
    source = <<-CR
      class Keyed
        macro key(name)
        end

        def self.key(name : String) : String
          name
        end

        key(1)
      end
      CR
    codes(source).should be_empty
  end

  it "lets a macro that accepts the call beat a def of another arity in a superclass" do
    source = <<-CR
      class Base
        macro key(name)
        end

        def self.key : String
          ""
        end
      end

      class Sub < Base
        key :user
      end
      CR
    codes(source).should be_empty
  end

  it "lets a top-level macro that accepts the call beat a top-level def" do
    source = <<-CR
      macro key(name)
      end

      def key(name : String) : String
        name
      end

      key(1)
      CR
    codes(source).should be_empty
  end

  it "lets the def win when the macro's arity does not fit" do
    source = <<-CR
      class Keyed
        macro key(first, second)
        end

        def self.key(name : String) : String
          name
        end

        key(1)
      end
      CR
    codes(source).should eq(["type_mismatch"])
  end

  it "lets the def win when the macro rejects a named argument the def accepts" do
    source = <<-CR
      class Keyed
        macro key(name)
        end

        def self.key(name : Int32, flag : Bool = false) : String
          ""
        end

        def self.go : Int32
          key(1, flag: true).size
        end
      end
      CR
    codes(source).should be_empty
  end

  it "lets a def in a subclass shadow a macro in its superclass" do
    source = <<-CR
      class Base
        macro key(name)
        end
      end

      class Sub < Base
        def self.key(name : Int32, flag : Bool = false) : String
          ""
        end

        def self.go : Int32
          key(1, flag: true).size
        end
      end
      CR
    codes(source).should be_empty
  end

  it "checks a call against the subclass's def, not the superclass macro it shadows" do
    source = <<-CR
      class Base
        macro key(name)
        end
      end

      class Sub < Base
        def self.key(name : String) : String
          name
        end

        key(1)
      end
      CR
    codes(source).should eq(["type_mismatch"])
  end
end

private record Caller, name : String, body : String, refused : Array(String)

private PROTECTED_CALLERS = {
  Caller.new("a type outside both",
    "module Lib; class Peer; def go(k : App::Kid); CALLS; end; end; end",
    ["mixed", "own"]),
  Caller.new("a type beside the receiver",
    "module App; class Same; def go(k : Kid); CALLS; end; end; end",
    ["mixed", "based"]),
  Caller.new("a type sharing the superclass",
    "module App; class Sub < Lib::Base; def go(k : Kid); CALLS; end; end; end", ["mixed"]),
  Caller.new("a type sharing the module",
    "module App; class Mix; include Outside; def go(k : Kid); CALLS; end; end; end", ["based"]),
  Caller.new("a top-level subclass", "class Top < Lib::Base; def go(k : App::Kid); CALLS; end; end",
    ["mixed", "own"]),
  Caller.new("a top-level method", "def free(k : App::Kid); CALLS; end", ["mixed", "based", "own"]),
}

describe Heucristic::Check::Calls, "protected methods" do
  PROTECTED_CALLERS.each do |caller|
    it "judges #{caller.name} by the type that defines the method, as `crystal build` does" do
      refused = ["mixed", "based", "own"].select do |name|
        codes(<<-CR + caller.body.sub("CALLS", "k.#{name}")).includes?("protected_call")
          module Outside
            protected def mixed; end
          end
          module Lib
            class Base
              protected def based; end
            end
          end
          module App
            class Kid < Lib::Base
              include Outside
              protected def own; end
            end
          end

          CR
      end
      refused.should eq(caller.refused)
    end
  end

  it "accepts a call from a type whose superclass is beside the one that defines the method" do
    codes(<<-CR).should eq(Array(String).new)
      module Lib
        class Base
          protected def based; end
        end
        class Peer
        end
      end
      class Near < Lib::Peer
        def go(base : Lib::Base) : Nil
          base.based
        end
      end
      CR
  end

  it "accepts a call from a superclass of the type that defines the method" do
    codes(<<-CR).should eq(Array(String).new)
      class Root
        def go(leaf : App::Leaf) : Nil
          leaf.own
        end
      end
      module App
        class Leaf < Root
          protected def own; end
        end
      end
      CR
  end

  it "names the type that defines the method" do
    messages = found(<<-CR).map(&.message)
      module Lib
        class Base
          protected def based; end
          protected def self.made; end
        end
      end
      class Kid < Lib::Base
      end

      def go(kid : Kid) : Nil
        kid.based
        Kid.made
      end
      CR
    messages.should eq([
      "protected method 'based' called for Lib::Base",
      "protected method 'made' called for Lib::Base.class",
    ])
  end

  it "accepts a call from a module when a type including it may make it" do
    codes(<<-CR).should eq(Array(String).new)
      module Lib
        class Base
          protected def based; end
        end
      end
      module Mixed
        def go(base : Lib::Base) : Nil
          base.based
        end
      end
      class Kid < Lib::Base
        include Mixed
      end
      CR
  end
end

describe Heucristic::Check::Calls, "super in a module" do
  source = <<-CR
    module Named
      def nick : String
      end
    end

    module Loud
      def nick : String
        super
      end
    end

    class Person
      include Named
      include Loud
    end

    class Orphan
      def nick : String
        super
      end
    end
    CR

  it "leaves the method above to whatever includes the module (crystal build: compiles)" do
    codes(source).should eq(["no_superclass_method"])
  end
end

describe Heucristic::Check::Calls, "the question methods of a flags enum" do
  it "accepts none? but not all? (crystal build: undefined method 'all?' for Fl)" do
    source = <<-CR
      struct Value < Object
      end

      struct Enum < Value
      end

      @[Flags]
      enum Fl
        A
      end

      Fl::None.none?
      Fl::A.a?
      Fl::A.all?
      CR

    found(source).map(&.message).should eq(["undefined method 'all?' for Fl"])
  end
end

describe Heucristic::Check::Calls, "a union argument" do
  source = <<-CR
    struct Nil
    end

    class Page
      def like?(other : Page) : Bool
      end

      def like?(other : Nil) : Bool
      end
    end

    class Reader
      @other : Page | Nil = nil
      @wrong : Page | Bool = false

      def go(page : Page) : Nil
        page.like?(@other)
        page.like?(@wrong)
      end
    end
    CR

  it "splits its members between overloads (crystal build: only the second call fails)" do
    found(source).map(&.message.lines.first).should eq([
      "no overload matches 'Page#like?' with type Page | Bool",
    ])
  end
end

describe Heucristic::Check::Calls, "a class typed as a module's class" do
  source = <<-CR
    module Mark
    end

    class Marked
      include Mark

      def initialize(@size : Int32)
      end
    end

    def build(type : Mark.class)
      type.new(1)
    end

    Mark.nope
    CR

  it "leaves the call to the classes that include it (crystal build: only nope fails)" do
    found(source).map(&.message).should eq(["undefined method 'nope' for Mark.class"])
  end
end

describe Heucristic::Check::Calls, "a class method of Class" do
  it "is one of every class (crystal build: compiles)" do
    source = <<-CR
      class Class
        def self.|(other)
        end
      end

      struct Nil
      end

      def read(type)
      end

      read(String | Nil)
      CR
    codes(source).should be_empty
  end
end

describe Heucristic::Check::Calls, "previous_def after a macro" do
  source = <<-CR
    class Counted
      macro rates(name)
        def update : Int32
        end
      end

      rates a

      def update : Int32
        previous_def
      end
    end

    class Plain
      def update : Int32
        previous_def
      end
    end
    CR

  it "trusts that the macro defined it (crystal build: only Plain fails)" do
    found(source).map(&.span.start_line).should eq([PRELUDE.lines.size + 15])
  end
end

describe Heucristic::Check::Calls, "a method defined on a named type" do
  it "is inside that type's class (crystal build: only nope fails)" do
    source = <<-CR
      class Shop
        def self.open(size : Int32) : Int32
        end
      end

      def Shop.busy : Int32
        open(1)
        nope
      end
      CR
    found(source).map(&.message).should eq([
      "undefined local variable or method 'nope' for Shop.class",
    ])
  end
end

private RETURNED = <<-CR
  struct Value < Object
  end

  struct Nil < Value
  end

  class Shop
    def go : Shop
      self
    end
  end

  CR

describe Heucristic::Check::Calls, "a method that never returns part of its declared type" do
  {
    "def f : Shop?\n  Shop.new\nend\nf.go"                                               => 0,
    "def f : Shop?\n  Shop.new\nend\nx = f\nx.go"                                        => 0,
    "def g : Shop?\n  Shop.new\nend\ndef f : Shop?\n  g\nend\nf.go"                      => 0,
    "def f(b : Bool) : Shop?\n  return Shop.new if b\n  f(true)\nend\nf(true).go"        => 0,
    "def f(b : Bool) : Shop?\n  return if b\n  Shop.new\nend\nf(true).go"                => 1,
    "def f(b : Bool) : Shop?\n  b ? Shop.new : nil\nend\nf(true).go"                     => 1,
    "def f(b : Bool) : Shop?\n  Shop.new if b\nend\nf(true).go"                          => 1,
    "def f(x) : Shop?\n  x ? Shop.new : x.other\nend\nf(1).go"                           => 1,
    "def g(b : Bool) : Shop?\n  Shop.new if b\nend\ndef f : Shop?\n  g(true)\nend\nf.go" => 1,
  }.each do |source, count|
    it "finds #{count} in #{source.inspect} (crystal build)" do
      found(RETURNED + source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "code whose receiver only the compiler knows" do
  {
    "module Extra\n  def self.make : Nil\n  end\n\n" \
    "  def go : Nil\n    nope\n  end\nend" => 0,
    "module Extra\n  extend self\n\n" \
    "  def go : Nil\n    nope\n  end\nend" => 1,
    "module Extra\n  extend self\n\n" \
    "  def self.make : Nil\n  end\n\n" \
    "  def go : Nil\n    go\n    make\n  end\nend" => 0,
    "module Extra\n  def self.make : Nil\n    nope\n  end\nend" => 1,
    "class Shop\n  def go : Nil\n    nope\n  end\nend"          => 1,
    "class Shop\nend\n\ndef take(shop : Shop) : Nil\nend\n\n" \
    "module Extra\n  def go : Nil\n    take(self)\n  end\nend" => 0,
    "struct Value < Object\nend\n\n" \
    "struct Class < Value\nend\n\n" \
    "def build(kind : Class) : Nil\n  kind.build\nend" => 0,
    "macro test(&block)\n  target = 1\n  {{ block.body }}\nend\n\n" \
    "test do\n  target\nend" => 0,
    "macro test(&block)\n  {{ block.body }}\nend\n\n" \
    "test do\n  target\nend" => 1,
    "module Extra\n  macro build(kind)\n  end\nend\n\nbuild" => 0,
    "module Extra\n  def go : Nil\n  end\nend\n\n" \
    "extend Extra\ngo\nnope" => 1,
    "alias Named = Shop\n\nclass Shop\n  def go : Nil\n  end\nend\n\n" \
    "class Named\n  def twice : Nil\n    go\n  end\nend" => 0,
    "struct Value < Object\nend\n\n" \
    "struct Struct < Value\nend\n\n" \
    "lib C\n  struct Pair\n    left : Int32\n  end\nend\n\n" \
    "C::Pair.new(left: 1)" => 0,
    "module Left\nend\n\nmodule Right\nend\n\nclass Shop\n  include Left\nend\n\n" \
    "def take(right : Right) : Nil\nend\n\n" \
    "def go(left : Left) : Nil\n  take(left)\nend" => 0,
    "module Left\nend\n\nclass Shop\nend\n\n" \
    "def take(shop : Shop) : Nil\nend\n\n" \
    "def go(left : Left) : Nil\n  take(left)\nend" => 0,
    "module Left\nend\n\nclass Shop\nend\n\nclass Other\n  include Left\nend\n\n" \
    "def take(shop : Shop) : Nil\nend\n\n" \
    "def go(left : Left) : Nil\n  take(left)\nend" => 1,
    "module Extra\n  def go : Nil\n    self.size\n  end\nend\n\n" \
    "class Shop\n  def size : Nil\n  end\nend\n\n" \
    "class Below < Shop\n  include Extra\nend" => 0,
    "module Extra\n  def go : Nil\n    self.size\n  end\nend\n\n" \
    "class Shop\nend\n\n" \
    "class Below < Shop\n  include Extra\nend" => 1,
    "macro build(kind)\nend\n\nbuild" => 1,
  }.each do |source, count|
    it "finds #{count} in #{source.inspect}" do
      found(source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "a call with more combinations of types than are tried" do
  types = Array.new(5) { |index| "class T#{index}\nend\n" }.join
  union = Array.new(5) { |index| "T#{index}" }.join(" | ")

  { {1, 1}, {2, 1}, {3, 0} }.each do |arguments, count|
    it "finds #{count} with #{arguments} arguments of 5 types" do
      wanted = Array.new(arguments) { |index| "a#{index} : Shop" }.join(", ")
      given = Array.new(arguments) { |index| "  @b#{index} : #{union} = T0.new\n" }.join
      passed = Array.new(arguments) { |index| "@b#{index}" }.join(", ")
      source = "#{types}class Shop\nend\n\ndef take(#{wanted}) : Nil\nend\n\n" \
               "def take(#{wanted.gsub("Shop", "T0")}) : Nil\nend\n\n" \
               "class Reader\n#{given}\n  def go : Nil\n    take(#{passed})\n  end\nend"
      found(source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "self after a type test" do
  {
    "self.gone if self.responds_to?(:gone)"                 => 0,
    "return unless self.responds_to?(:gone)\n    self.gone" => 0,
    "self.kept if self.is_a?(Kept)"                         => 0,
    "self.gone unless self.responds_to?(:gone)"             => 1,
    "self.gone if self.is_a?(Apart)"                        => 0,
    "self.gone if self.is_a?(Shop)"                         => 1,
  }.each do |body, count|
    it "finds #{count} in #{body.inspect} (crystal build)" do
      source = <<-CR
        class Apart
        end

        class Shop
          def go : Nil
            #{body}
          end
        end

        class Kept < Shop
          def kept : Nil
          end
        end
        CR
      found(source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "super in a class method" do
  {"find" => 0, "seek" => 1}.each do |name, count|
    it "finds #{count} in one named #{name} below an extended module (crystal build)" do
      source = <<-CR
        module Finders
          def find : Nil
          end
        end

        class Record
          extend Finders
        end

        class Post < Record
          def self.#{name} : Nil
            super
          end
        end
        CR
      found(source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "a macro with the name of a method subclasses define" do
  {
    "class Plus < Operator\n  def name : Nil\n  end\nend" => 0,
    "class Plus < Operator\nend"                          => 1,
  }.each do |below, count|
    it "finds #{count} with #{below.inspect} (crystal build)" do
      source = <<-CR
        abstract class Operator
          macro name(text)
          end

          def show : Nil
            name
          end
        end

        #{below}
        CR
      found(source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "a method returning a nilable argument" do
  prelude = <<-CR
    struct Value < Object
    end

    struct Nil < Value
    end

    class Shop
      def go : Nil
      end
    end

    def lookup(key)
      key
    end

    def fetch(key : Shop, default : Shop?) : Shop?
      lookup(key)
    end

    def find(key : Shop) : Shop?
      lookup(key)
    end

    CR

  {
    "fetch(Shop.new, Shop.new).go" => 0,
    "fetch(Shop.new, nil).go"      => 1,
    "find(Shop.new).go"            => 1,
  }.each do |call, count|
    it "finds #{count} in #{call.inspect}" do
      found(prelude + call).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "a macro that defines a method of its own name" do
  job = <<-CR
    class Job
      def self.queue : Nil
      end

      macro queue(name)
      end
    end

    CR

  {"queue 1" => 0, "queue 1, 2" => 1}.each do |call, count|
    it "finds #{count} in #{call.inspect} (crystal build)" do
      files = {
        "/project/a.cr"  => "#{job}class Mail < Job\n  #{call}\nend",
        "<macros: main>" => "class ::Mail\n  def self.queue : Nil\n  end\nend",
      }
      codes_across(files, "/project/a.cr").size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "a macro that returns for its caller" do
  macros = <<-CR
    struct Value < Object
    end

    struct Nil < Value
    end

    class Shop
      def go : Nil
      end
    end

    def pick : Shop?
    end

    macro leave
      return
    end

    macro leave_after(code)
      {{ code }}
      leave
    end

    macro either(code)
      {% if code %}
        leave
      {% else %}
        leave
      {% end %}
    end

    macro keeping(code)
      %kept = {{ code }}
      {{ code }}
      leave
    end

    macro branching(code)
      if {{ code }}
        leave
      elsif pick
        return
      else
        leave_after 1
      end
    end

    macro partly(code)
      if {{ code }}
        leave
      elsif pick
        return
      end
    end

    macro sometimes(code)
      return if {{ code }}
    end

    macro half(code)
      {% if code %}
        leave
      {% else %}
        1
      {% end %}
    end

    macro stay
      1
    end

    macro circling
      circling
    end

    CR

  {
    "leave"         => 0,
    "leave_after 1" => 0,
    "either 1"      => 0,
    "keeping 1"     => 0,
    "branching 1"   => 0,
    "partly 1"      => 1,
    "sometimes 1"   => 1,
    "half 1"        => 1,
    "stay"          => 1,
    "circling"      => 1,
  }.each do |call, count|
    it "finds #{count} after `#{call} unless x`" do
      source = "#{macros}def run : Nil\n  x = pick\n  #{call} unless x\n  x.go\nend"
      found(source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "new on an abstract class" do
  {
    "abstract class Shop\n  def self.new : Int32\n    1\n  end\nend" => 0,
    "abstract class Shop\nend"                                       => 1,
    "abstract class Shop\n  def new : Int32\n    1\n  end\nend"      => 1,
  }.each do |shop, count|
    it "finds #{count} with #{shop.inspect} (crystal build)" do
      found("#{shop}\n\nShop.new").size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "a value typed as a module" do
  prelude = <<-CR
    struct Value < Object
    end

    struct Nil < Value
    end

    module Lister
      def each : Nil
      end

      def once : Nil
      end
    end

    class Names
      include Lister

      def each(& : Int32 ->) : Nil
      end
    end

    def same(other : Reference) : Nil
    end

    def same(other : Nil) : Nil
    end

    CR

  {
    "list.each { }" => 0,
    "list.each"     => 0,
    "list.once { }" => 1,
    "same(list)"    => 0,
    "same(maybe)"   => 0,
  }.each do |call, count|
    it "finds #{count} in #{call} (crystal build, called with a Names)" do
      source = "#{prelude}def run(list : Lister, maybe : Lister?) : Nil\n  #{call}\nend"
      found(source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "a delegated method" do
  {
    "Shop.new.open(1, at: 2)" => 0,
    "Shop.new.shut(1, at: 2)" => 1,
  }.each do |call, count|
    it "finds #{count} in #{call} (crystal build)" do
      source = <<-CR
        class Object
          macro delegate(*methods, to object)
          end
        end

        class Door
          def open(a : Int32, at : Int32) : Nil
          end
        end

        class Shop
          delegate open, to: @door

          def initialize
            @door = Door.new
          end

          def shut(a : Int32) : Nil
          end
        end

        #{call}
        CR
      found(source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "an instance variable set from a local in a macro branch" do
  {
    "once { b = 1; @free = b }"          => 0,
    "once { b, c = {1, 2}; @free = c }"  => 0,
    "once { b = 1; @free = missing }"    => 1,
    "once { once { b = 1 }; @free = b }" => 1,
  }.each do |body, count|
    it "finds #{count} in #{body.inspect} (crystal build)" do
      source = <<-CR
        class Shop
          @free : Int32 = 0

          def once(&) : Nil
            yield
          end

          def run : Nil
            {% if true %}
              #{body}
            {% end %}
          end
        end
        CR
      found(source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "a restriction named like a type of an included module" do
  {
    "include Helpers" => {0, 1},
    "include Other"   => {1, 0},
  }.each do |mixin, (number, columns)|
    it "takes the included type first with #{mixin} (crystal build)" do
      source = <<-CR
        module Mig
          class Columns
          end

          module Helpers
            alias Columns = Int32
          end

          module Other
          end

          class Index
            #{mixin}

            def self.make(columns : Columns) : Nil
            end
          end
        end

        CR
      found("#{source}Mig::Index.make(1)").size.should eq(number)
      found("#{source}Mig::Index.make(Mig::Columns.new)").size.should eq(columns)
    end
  end
end

describe Heucristic::Check::Calls, "a call in a block a macro takes" do
  source = <<-CR
    class Object
    end

    class Reference < Object
    end

    class Routes
      def socket : Nil
      end
    end

    class Router
      def draw(&) : Nil
        with Routes.new yield
      end
    end

    macro handing(&block)
      Router.new.draw do
        {{ block.body }}
      end
    end

    macro pasting(&block)
      {{ block.body }}
    end

    CR

  {"handing" => 0, "pasting" => 1}.each do |name, count|
    it "finds #{count} in the block of #{name} (crystal build)" do
      found("#{source}\n#{name} do\n  socket\nend").size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "a union of a module that extends itself" do
  source = <<-CR
    class Object
    end

    class Reference < Object
    end

    module Shared
      def real : Nil
      end
    end

    module Kept
      extend self
      extend Shared
    end

    module Fresh
      extend self
      extend Shared
    end

    def pick(token : Kept | Fresh) : Nil

    CR

  {"real" => 0, "unreal" => 1}.each do |name, count|
    it "finds #{count} for #{name} (crystal build)" do
      found("#{source}  token.#{name}\nend\npick(Kept)").size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "a method the compiler only types for another type" do
  prelude = "class Object\nend\n\nclass Reference < Object\nend\n\n"
  base = "abstract class Base\n  def go : Nil\n    self.nope\n  end\nend\n\n"
  loader = "module Loader\n  extend self\n\n  def go : Nil\n    nope\n  end\nend\n\n"
  value = "def go(base : Base) : Nil\n  base.nope\nend"

  {
    "an abstract class nothing extends"     => {base, 0},
    "an abstract class with a subclass"     => {"#{base}class Below < Base\nend", 1},
    "a value of a class nothing extends"    => {base + value, 0},
    "a class method of an abstract class"   => {base.sub("def go", "def self.go"), 1},
    "a module that extends itself"          => {loader, 1},
    "one that another type extends as well" => {"#{loader}class Conf\n  extend Loader\nend", 0},
  }.each do |situation, (source, count)|
    it "finds #{count} in #{situation} (crystal build)" do
      found(prelude + source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "methods written under one macro branch" do
  it "types the locals of each by its own body (crystal build)" do
    found(<<-CR).map(&.message[/'\w+'/]).should eq(["'one'", "'two'", "'three'"])
      class String
      end

      {% if true %}
        class Thing
          def first : Nil
            word = "a"
            word.one
          end

          def second(maybe : String | Nil) : Nil
            kept = maybe
            return if kept.nil?
            kept.two
          end

          def third : Nil
            {% if true %}
              inner = "a"
              inner.three
            {% end %}
          end
        end
      {% end %}
      CR
  end
end

describe Heucristic::Check::Calls, "a method a subclass overrides to return another type" do
  prelude = <<-CR
    class Object
    end

    class Good
      def set : Nil
      end
    end

    class Mock
    end

    class Store
      def self.build : Store
        new
      end

      def jar : Good
        Good.new
      end
    end

    class MockStore < Store
      def jar : Mock
        Mock.new
      end
    end

    CR

  plan = <<-CR
    abstract class Plan
      def self.build : Plan
        MockPlan.new
      end

      abstract def jar : Good
    end

    class MockPlan < Plan
      def jar : Mock
        Mock.new
      end
    end

    class GoodPlan < Plan
      def jar : Good
        Good.new
      end
    end

    def go : Nil
      Plan.build.jar.set
    end
    CR

  held = <<-CR
    class Held
      @store : Store = Store.new

      def go : Nil
        @store.jar.set
      end
    end
    CR

  {
    "a class method that builds its own class" => {"def go : Nil\n  Store.build.jar.set\nend", 0},
    "an instance variable"                     => {held, 1},
    "a value of an abstract class"             => {plan, 1},
  }.each do |situation, (body, count)|
    it "finds #{count} on #{situation} (crystal build)" do
      found("#{prelude}\n#{body}").size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "a local that macro code sets" do
  branch = "{% if true %}\n    word = 1\n  {% end %}"
  late = "{% begin %}\n    late\n  {% end %}\n  {% if true %}\n    late = 1\n  {% end %}"

  {
    "{% begin %}\n    word\n  {% end %}"                                              => 0,
    "word"                                                                            => 1,
    "{% begin %}\n    other\n  {% end %}"                                             => 1,
    late                                                                              => 1,
    "{% if true %}\n    late == 1\n  {% end %}\n  {% begin %}\n    late\n  {% end %}" => 2,
  }.each do |reader, count|
    it "finds #{count} when #{reader.inspect} reads it (crystal build)" do
      found("def go : Nil\n  #{branch}\n  #{reader}\nend").size.should eq(count)
    end
  end
end

describe Heucristic::Check::Calls, "a parameter declared as a union" do
  none = "struct Value < Object\nend\nstruct Nil < Value\nend\n"
  other = "class Other < Mid\n" \
          "  def initialize(y : Int32) : Nil\n    super()\n  end\nend\n"
  mid = "class Mid\n  def initialize : Nil\n  end\nend\n"
  widens = "class Shop\n" \
           "  def go(x : String?, n : Int32) : Nil\n    x.size\n    go(nil, n)\n  end\nend\n"
  takes = "class Shop\n  def go(x : String?) : Nil\n    x.size\n  end\nend\n"
  built = "class Shop\n  def initialize(x : String? = nil) : Nil\n    x.size\n  end\nend\n"
  wrapped = "class Shop\n  def go(x : String?) : Nil\n    previous_def(nil)\n  end\nend\n"
  middle = "class Shop\n  def go(n : Int32, x : String?, y : String? = nil) : Nil\n" \
           "    x.size\n  end\nend\n"
  named = "class Shop\n  def initialize(x : String? = \"a\") : Nil\n    x.size\n  end\nend\n"
  stall = "class Stall\n  def go(x : String?) : Nil\n  end\nend\n"
  passes = "def pass(shop : Shop, v : String?) : Nil\n  shop.go(v)\nend\n"
  sub = "class Sub < Shop\n" \
        "  def initialize(y : Int32) : Nil\n    super(nil)\n  end\nend\n"
  again = "class Shop\n" \
          "  def go(x : String?, n : Int32) : Nil\n    x.size\n    go(x, n)\n  end\nend\n"

  {
    {"a caller passing a String", takes + %(Shop.new.go("a")), 0},
    {"a caller passing nil too", takes + %(Shop.new.go("a")\nShop.new.go(nil)), 1},
    {"a caller whose argument is unknown", takes + %(Shop.new.go("a")\nShop.new.go(what)), 1},
    {"a caller passing a splat", takes + %(Shop.new.go("a")\nShop.new.go(*{nil})), 1},
    {"no caller", takes, 1},
    {"a splat that shifts the arguments",
     middle + %(Shop.new.go(1, "a")\nShop.new.go(*{1, nil}, "a")), 1},
    {"another class's method given nil",
     takes + stall + %(Shop.new.go("a")\nStall.new.go(nil)), 0},
    {"a constructor left to a String default", named + "Shop.new", 0},
    {"a later def passing nil to previous_def", takes + wrapped + %(Shop.new.go("a")), 1},
    {"a String passed through a method", takes + passes + %(pass(Shop.new, "a")), 0},
    {"nil passed through a method", takes + passes + "pass(Shop.new, nil)", 1},
    {"a constructor given a String", built + %(Shop.new("a")), 0},
    {"a constructor given a named String", built + %(Shop.new(x: "a")), 0},
    {"a constructor left to its default", built + "Shop.new", 1},
    {"a subclass passing nil to super", built + sub + %(Shop.new("a")\nSub.new(1)), 1},
    {"a missing class built elsewhere", built + %(Shop.new("a")\nMissing.new(1)), 0},
    {"a missing generic built elsewhere", built + %(Shop.new("a")\nMissing(Int32).new(1)), 0},
    {"an unknown value with too many arguments", takes + %(Shop.new.go("a")\nwhat.go(1, 2)), 0},
    {"an unknown value that could be it", takes + %(Shop.new.go("a")\nwhat.go(1)), 1},
    {"super in an unrelated class", built + mid + other + %(Shop.new("a")), 0},
    {"a method passing nil to itself", widens + %(Shop.new.go("a", 1)), 1},
    {"a method passing it to itself", again + %(Shop.new.go("a", 1)), 0},
  }.each do |described, source, count|
    it "finds #{count} missing methods with #{described} (crystal build)" do
      found(none + source).count(&.rule.undefined_on_member?).should eq(count)
    end
  end

  it "keeps the declared type of a method another file passes nil through previous_def" do
    files = {
      "/project/a.cr" => none + takes + %(Shop.new.go("a")),
      "/project/b.cr" => wrapped,
    }
    codes_across(files, "/project/a.cr").should eq(["undefined_on_member"])
  end

  it "keeps the declared type of a method the library may call" do
    base = "class Base\n  def go(x : String?) : Nil\n  end\nend\n"
    shop = none + takes.sub("class Shop", "class Shop < Base") + %(Shop.new.go("a"))
    files = {"/crystal/base.cr" => base, "/project/a.cr" => shop}
    codes_across(files, "/project/a.cr").should eq(["undefined_on_member"])
  end
end

describe Heucristic::Check::Calls, "a class with many subclasses" do
  it "does not search every subclass again for each call" do
    few = allocations { found(called_with_subclasses(5)) }
    many = allocations { found(called_with_subclasses(100)) }

    many.should be < few * 2
  end

  {
    "Base.new(1)"        => 0,
    "Base.new(1, 2)"     => 1,
    "Base.new"           => 1,
    "kind.new"           => 1,
    "kind.new(1, 2, 3)"  => 1,
    "Base.shared"        => 0,
    "Base.only_kid"      => 1,
    "kind.only_kid"      => 0,
    "kind.lent"          => 0,
    "kind.nope"          => 1,
    "base.kid_method"    => 0,
    "base.only_kid"      => 1,
    "base.nope"          => 1,
    "base.shared_method" => 0,
  }.each do |call, count|
    it "finds #{count} problems in #{call}" do
      found(<<-CR).size.should eq(count)
        module Lent
          def lent : Nil
          end
        end
        class Base
          def initialize(a : Int32) : Nil
          end
          def self.shared : Nil
          end
          def shared_method : Nil
          end
        end
        class Kid < Base
          extend Lent
          def initialize(a : Int32, b : Int32) : Nil
          end
          def self.only_kid : Nil
          end
          def kid_method : Nil
          end
        end
        class Bare < Base
        end
        def go(base : Base, kind : Base.class) : Nil
          #{call}
        end
        CR
    end
  end
end

describe Heucristic::Check::Calls, "calls that a subclass answers" do
  {
    "Crate(Int32).new(1)"       => 0,
    "Crate(Int32).new(1, 2)"    => 1,
    "SHAPE.area"                => 0,
    "SHAPE.volume"              => 1,
    "kind.new(1, 2)"            => 0,
    "kind.new(1)"               => 1,
    "empty.new"                 => 0,
    "empty.new(1)"              => 1,
    "empty.new; kind.new(1, 2)" => 0,
    "open.missing"              => 0,
    "open.go(1)"                => 0,
    "open.go(1, 2)"             => 0,
    "shape.go"                  => 1,
    "empty.volume"              => 1,
  }.each do |call, count|
    it "finds #{count} problems in #{call}" do
      found(<<-CR).size.should eq(count)
        class Crate(T)
          def initialize(a : T) : Nil
          end
        end
        class Sealed < Crate(Int32)
          def initialize(a : Int32, b : Int32) : Nil
          end
        end
        abstract class Shape
        end
        class Square < Shape
          def initialize(a : Int32, b : Int32) : Nil
          end
          def area : Int32
            1
          end
        end
        abstract class Empty
        end
        class Emptier < Empty
        end
        class Open
          def go : Nil
          end
        end
        class Opener < Open
          def go(a : Int32) : Nil
          end
          macro method_missing(call)
          end
        end
        def pick : Shape
          Square.new(1, 2)
        end
        SHAPE = pick
        def go(shape : Shape, kind : Shape.class, empty : Empty.class, open : Open) : Nil
          #{call}
        end
        CR
    end
  end
end

private def called_with_subclasses(count : Int32) : String
  String.build do |io|
    io << "class Base\n  def initialize(a : Int32) : Nil\n  end\n  def go : Nil\n  end\nend\n"
    count.times { |index| io << "class Kid" << index << " < Base\nend\n" }
    io << "def call(base : Base, kind : Base.class) : Nil\n"
    100.times { io << "  base.go\n  kind.new(1)\n" }
    io << "end\n"
  end
end

describe Heucristic::Check::Calls, "a class method of an included module" do
  {
    {"Holder.make", "undefined_method", "undefined method 'make' for Holder.class"},
    {"Below.make", "no_superclass_method", "undefined method 'make' for Object"},
  }.each do |call, code, error|
    it "reports #{call} (crystal build: #{error})" do
      source = <<-CR
        module Tools
          def self.make : Int32
            1
          end
        end
        class Holder < Reference
          include Tools
        end
        class Below < Reference
          include Tools
          #{"def self.make : Int32\n    super\n  end" if call == "Below.make"}
        end
        #{call}
        CR
      codes(source).should eq([code])
    end
  end
end

describe Heucristic::Check::Calls, "super into an included module" do
  it "accepts one from an instance method (crystal build: compiles)" do
    source = <<-CR
      module Tools
        def make : Int32
          1
        end
      end
      class Holder < Reference
        include Tools
        def make : Int32
          super
        end
      end
      CR
    codes(source).should be_empty
  end
end
