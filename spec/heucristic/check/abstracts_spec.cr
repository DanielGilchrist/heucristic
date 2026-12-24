require "../../spec_helper"

private def unimplemented(source : String, uncompiled : String? = nil) : Array(String)
  path = "/project/a.cr"
  tree = Heucristic::Syntax.parse(source, path)
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  workspace.update(
    Heucristic::Index::Collector.collect(
      path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
    )
  )
  if uncompiled
    other = Heucristic::Syntax.parse(uncompiled, "/project/b.cr")
    raise "unexpected syntax error" unless other.is_a?(Crystal::ASTNode)

    workspace.update(
      Heucristic::Index::Collector.collect(
        "/project/b.cr", Heucristic::Document::Text.new(uncompiled), other, SPEC_CRYSTAL
      )
    )
  end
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
  Heucristic::Check::Abstracts.new(environment).run(sites, findings)
  findings.map(&.message)
end

describe Heucristic::Check::Abstracts do
  it "accepts a def declared beside the abstract def in the abstract class itself" do
    source = <<-CR
      class Object
      end

      class Reference < Object
      end

      abstract class Display
        abstract def width : Int32
        getter width : Int32

        def initialize(@width : Int32)
        end
      end

      class Canvas < Display
      end
      CR
    unimplemented(source).should be_empty
  end

  it "reports an abstract def nothing implements" do
    source = <<-CR
      class Object
      end

      class Reference < Object
      end

      abstract class Display
        abstract def width : Int32
      end

      class Canvas < Display
      end
      CR
    unimplemented(source).should eq([
      "abstract `def Display#width()` must be implemented by Canvas",
    ])
  end
end

describe Heucristic::Check::Abstracts, "a type that may never be concrete" do
  prelude = <<-CR
    class Object
    end

    class Reference < Object
    end

    abstract class Base
      abstract def run : Nil
    end

    macro only(&block)
      {% if flag?(:pair) %}
        {{ block.body }}
      {% end %}
    end

    macro always(&block)
      {{ block.body }}
    end

    CR

  {
    "class Later\nend\n\nabstract class Later\n  abstract def run : Nil\nend" => 0,
    "only do\n  class Job < Base\n  end\nend"                                 => 0,
    "always do\n  class Job < Base\n  end\nend"                               => 1,
    "class Job < Base\nend"                                                   => 1,
  }.each do |source, count|
    it "finds #{count} in #{source.inspect} (crystal build)" do
      unimplemented(prelude + source).size.should eq(count)
    end
  end
end

describe Heucristic::Check::Abstracts, "an abstract def in a file nothing requires" do
  it "is not required, because the compiler never sees it" do
    source = "class Object\nend\n\nclass Reference < Object\nend\n\n" \
             "abstract class Base\nend\n\nclass Page < Base\nend"
    declared = "abstract class Base\n  abstract def run : Nil\nend"
    unimplemented(source, uncompiled: declared).should be_empty
    unimplemented("#{source}\n\n#{declared}").size.should eq(1)
  end
end
