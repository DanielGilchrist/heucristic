require "../../spec_helper"

private PRELUDE = <<-CR
  class Object
  end

  class Reference < Object
  end

  struct Int32
  end

  CR

private def instance_var_findings(body : String) : Array(String)
  source = PRELUDE + body
  path = "/project/a.cr"
  text = Heucristic::Document::Text.new(source)
  tree = Heucristic::Syntax.parse(source, path)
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
  environment = Heucristic::Check::Environment.new(
    workspace, types, methods, receiver, settled, "/project"
  )
  sites = Heucristic::Index::Sites.of(path, text, tree, SPEC_CRYSTAL)
  findings = Array(Heucristic::Check::Finding).new
  Heucristic::Check::InstanceVars.new(environment).run(sites, findings)
  findings.map(&.message)
end

describe Heucristic::Check::InstanceVars do
  it "checks an assignment against a file-private declared type" do
    source = <<-CR
      private class Wrapper
      end

      class Holder
        @wrapper : Wrapper

        def initialize
          @wrapper = Wrapper.new
        end

        def reset : Nil
          @wrapper = 1
        end
      end
      CR
    instance_var_findings(source).should eq([
      "instance variable '@wrapper' of Holder must be Wrapper, not Int32",
    ])
  end

  it "takes an out argument as assigning a declared or an undeclared variable" do
    source = <<-CR
      lib LibFoo
        fun time(out : Int32*) : Int32
      end

      class Holder
        @declared : Int32

        def initialize
          LibFoo.time(out @declared)
          LibFoo.time(out @inferred)
        end

        def read : Int32
          @inferred
        end
      end
      CR
    instance_var_findings(source).should be_empty
  end

  it "takes a splat target as assigning nothing, as the compiler does" do
    source = <<-CR
      class Holder
        @declared : Int32

        def initialize(list : Int32)
          *@declared, last = list
          *@inferred, other = list
        end
      end
      CR
    instance_var_findings(source).should eq([
      "can't infer the type of instance variable '@inferred' of Holder",
      "this 'initialize' doesn't explicitly initialize instance variable '@declared' of Holder, " \
      "rendering it nilable",
    ])
  end

  it "lets a later assignment widen a variable a parameter types, as the compiler does" do
    source = <<-CR
      struct Nil
      end

      class Holder
        def initialize(@value : Int32)
        end

        def clear : Nil
          @value = nil
        end
      end
      CR
    instance_var_findings(source).should be_empty
  end

  it "holds a subclass to the type its superclass declares" do
    source = <<-CR
      struct Char
      end

      class Parent
        @value : Int32 = 1
      end

      class Child < Parent
        def change : Nil
          @value = 'c'
        end
      end
      CR
    instance_var_findings(source).should eq([
      "instance variable '@value' of Parent must be Int32, not Char",
    ])
  end

  it "wants every initialize to set a variable a parameter types, unless it is nilable" do
    source = <<-CR
      struct Nil
      end

      class Holder
        def initialize(@value : Int32, @cleared : Int32)
        end

        def initialize
        end

        def clear : Nil
          @cleared = nil
        end
      end
      CR
    instance_var_findings(source).should eq([
      "this 'initialize' doesn't explicitly initialize instance variable '@value' of Holder, " \
      "rendering it nilable",
    ])
  end

  it "takes an initialize that calls another as setting everything (crystal build: compiles)" do
    source = <<-CR
      class Holder
        @value : Int32

        def initialize(@value : Int32)
        end

        def initialize(first : Int32, second : Int32)
          initialize(first)
        end

        def initialize(first : Int32, second : Int32, third : Int32)
          self.initialize(first)
        end
      end
      CR
    instance_var_findings(source).should eq([
      "this 'initialize' doesn't explicitly initialize instance variable '@value' of Holder, " \
      "rendering it nilable",
    ])
  end
end

describe Heucristic::Check::InstanceVars, "a constructor a later one replaces" do
  {
    {"a : Int32", "a : Int32, @at : Int32 = 1"}            => 0,
    {"a : Int32", "b : Int32, @at : Int32 = 1"}            => 0,
    {"a : Int32 = 1", "a : Int32, @at : Int32 = 1"}        => 0,
    {"", "@at : Int32 = 1"}                                => 0,
    {"a : Int32", "a : Int32, @at : Int32"}                => 1,
    {"a : Int32", "a, @at : Int32 = 1"}                    => 1,
    {"a : Int32", "a : Int32, *, @at : Int32 = 1"}         => 1,
    {"a : Int32", "a : Int32, @at : Int32 = 1, **options"} => 1,
    {"a : Int32, &", "a : Int32, @at : Int32 = 1"}         => 1,
  }.each do |(earlier, later), count|
    it "finds #{count} with (#{earlier}) then (#{later}) (crystal build)" do
      source = <<-CR
        class Run
          @at : Int32

          def initialize(#{earlier})
          end

          def initialize(#{later})
          end
        end
        CR
      instance_var_findings(source).size.should eq(count)
    end
  end

  it "keeps one that yields when the later one does not (crystal build)" do
    source = <<-CR
      class Run
        @at : Int32

        def initialize(a : Int32)
          yield
        end

        def initialize(a : Int32, @at : Int32 = 1)
        end
      end
      CR
    instance_var_findings(source).size.should eq(1)
  end
end

describe Heucristic::Check::InstanceVars, "a variable nothing assigns, read in an abstract class" do
  base = "abstract class Base\n  def go : Nil\n    @nope\n  end\nend\n"

  {base => 0, base.lchop("abstract ") => 1}.each do |source, count|
    it "finds #{count} in #{source.inspect} (crystal build)" do
      instance_var_findings(source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::InstanceVars, "an array of a parameter that callers narrow" do
  it "accepts one whose element type depends on the caller (crystal build: compiles)" do
    source = <<-CR
      class Array(T)
      end
      class String < Reference
      end
      struct Symbol
      end
      class Holder
        @fields : Array(String)

        def initialize(field : String | Symbol)
          @fields = [field]
        end
      end
      Holder.new("a")
      CR
    instance_var_findings(source).should be_empty
  end
end
