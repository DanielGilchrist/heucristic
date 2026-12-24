require "../../spec_helper"

private PRELUDE = <<-CR
  class Object
  end

  struct Value < Object
  end

  struct Nil < Value
  end

  struct Int32 < Value
  end

  class String < Object
  end

  class Shop
    def go(x : String | Int32 | Nil) : Nil
      case x
      in String then nil
      end
    end
  end

  CR

private def missing(source : String) : Array(String)
  full = PRELUDE + source
  tree = Heucristic::Syntax.parse(full, "/project/a.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  text = Heucristic::Document::Text.new(full)
  workspace = Heucristic::Index::Workspace.new
  workspace.update(
    Heucristic::Index::Collector.collect("/project/a.cr", text, tree, SPEC_CRYSTAL)
  )
  sites = Heucristic::Index::Sites.of("/project/a.cr", text, tree, SPEC_CRYSTAL)
  workspace.update_sites(sites)
  types = Heucristic::Resolve::Types.new(workspace)
  methods = Heucristic::Resolve::Methods.new(workspace, types)
  receiver = Heucristic::Resolve::Receiver.new(
    workspace, Heucristic::Index::Shims.new, types, methods
  )
  settled = Heucristic::Check::Settled.new(
    workspace, types, methods.descendants, true, Set(String).new, Set{"/project/a.cr"}, "/project",
    Array(String).new
  )
  environment = Heucristic::Check::Environment.new(
    workspace, types, methods, receiver, settled, "/project"
  )
  findings = Array(Heucristic::Check::Finding).new
  Heucristic::Check::Cases.new(environment).run(sites, findings)
  findings.flat_map(&.message.lines.select(&.starts_with?(" - ")).map(&.lchop(" - ")))
end

describe Heucristic::Check::Cases, "a parameter declared as a union" do
  {
    {"no caller", "", ["Int32", "Nil"]},
    {"a caller passing a String", %(Shop.new.go("a")), Array(String).new},
    {"a caller passing an Int32", "Shop.new.go(1)", ["Int32"]},
    {"callers passing all three", %(Shop.new.go("a")\nShop.new.go(1)\nShop.new.go(nil)),
     ["Int32", "Nil"]},
    {"a caller whose argument is unknown", "Shop.new.go(what)", ["Int32", "Nil"]},
  }.each do |described, source, names|
    it "misses #{names} with #{described} (crystal build)" do
      missing(source).should eq(names)
    end
  end
end
