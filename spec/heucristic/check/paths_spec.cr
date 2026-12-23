require "../../spec_helper"

private def undefined_constants(source : String) : Array(String)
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
  findings = Array(Heucristic::Check::Finding).new
  sites = Heucristic::Index::Sites.of(path, text, tree, SPEC_CRYSTAL)
  Heucristic::Check::Paths.new(environment).run(sites, findings)
  findings.map(&.message)
end

describe Heucristic::Check::Paths, "an argument of a macro called on a type" do
  prelude = <<-CR
    class Object
    end

    class Reference < Object
    end

    class Base
      macro pick(*names)
      end
    end

    class Below < Base
    end

    class Apart
      def self.pick(*names) : Nil
      end
    end

    CR

  it "accepts a name only the macro reads, declared or inherited (crystal build: compiles)" do
    undefined_constants("#{prelude}Base.pick(A)\nBelow.pick(B)").should eq(Array(String).new)
  end

  it "still reports one passed to a method of the same name" do
    undefined_constants("#{prelude}Apart.pick(C)").should eq(["undefined constant C"])
  end
end
