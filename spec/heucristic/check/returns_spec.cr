require "../../spec_helper"

private def mismatched(source : String) : Array(String)
  path = "/project/a.cr"
  tree = Heucristic::Syntax.parse(source, path)
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  workspace.update(
    Heucristic::Index::Collector.collect(
      path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
    )
  )
  types = Heucristic::Resolve::Types.new(workspace)
  methods = Heucristic::Resolve::Methods.new(workspace, types)
  settled = Heucristic::Check::Settled.new(
    workspace, types, methods.descendants, true, Set(String).new, Set{path}, "/project",
    Array(String).new
  )
  findings = Array(Heucristic::Check::Finding).new
  receiver = Heucristic::Resolve::Receiver.new(
    workspace, Heucristic::Index::Shims.new, types, methods
  )
  environment = Heucristic::Check::Environment.new(
    workspace, types, methods, receiver, settled, "/project"
  )
  text = Heucristic::Document::Text.new(source)
  sites = Heucristic::Index::Sites.of(path, text, tree, SPEC_CRYSTAL)
  Heucristic::Check::Returns.new(environment).run(sites, findings)
  findings.map(&.message)
end

describe Heucristic::Check::Returns, "a parameter typed wider than the return type" do
  {
    "def f(x : Base) : Below\n  x\nend"  => 0,
    "def f(x : Below) : Base\n  x\nend"  => 0,
    "def f(x : Apart) : Below\n  x\nend" => 1,
    "def f : Below\n  Base.new\nend"     => 1,
  }.each do |body, count|
    it "finds #{count} in #{body.inspect} (crystal build, called with a Below)" do
      source = <<-CR
        class Object
        end

        class Reference < Object
        end

        class Base
        end

        class Below < Base
        end

        class Apart
        end

        #{body}
        CR
      mismatched(source).size.should eq(count)
    end
  end
end
