require "../../spec_helper"
require "../../support/receivers"

private WRAPPER = <<-CR
  struct Int32
  end

  struct Enum
    macro number(name, &block)
      enum {{name.id}}
        {{block.body}}
      end
    end
  end

  module Shop
    Enum.number Kind do
      Log = 4
    end
  end

  CR

private def constant_in(files : Hash(String, String), name : String) : String
  workspace = Heucristic::Index::Workspace.new
  files.each do |path, source|
    tree = Heucristic::Syntax.parse(source, path)
    raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

    text = Heucristic::Document::Text.new(source)
    workspace.update(Heucristic::Index::Collector.collect(path, text, tree, SPEC_CRYSTAL))
  end
  types = Heucristic::Resolve::Types.new(workspace)
  methods = Heucristic::Resolve::Methods.new(workspace, types)
  receiver = Heucristic::Resolve::Receiver.new(
    workspace, Heucristic::Index::Shims.new, types, methods
  )
  context = Heucristic::Syntax::Context.new(
    Array(Heucristic::Index::Identity).new, Array(String).new, nil, "/a.cr"
  )
  receiver.type_of(Crystal::Path.new(name.split("::")), context,
    Array(Heucristic::Resolve::Visit).new, Array(Heucristic::Resolve::Binding).new).to_s
end

describe Heucristic::Resolve::Receiver, "a constant in a block that a macro puts in a type" do
  it "does not count as one of the module around the call (crystal run: Logger)" do
    logger = "class Logger\nend\n\nmodule Shop\n  Log = Logger.new\nend\n"
    constant_in({"/a.cr" => WRAPPER, "/b.cr" => logger}, "Shop::Log").should eq("Logger")
  end

  it "is unknown when it is the only one" do
    constant_in({"/a.cr" => WRAPPER}, "Shop::Log").should start_with("unknown (macro")
  end
end
