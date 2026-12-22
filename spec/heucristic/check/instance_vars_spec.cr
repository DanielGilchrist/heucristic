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
end
