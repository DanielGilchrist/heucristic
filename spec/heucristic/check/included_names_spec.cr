require "../../spec_helper"

private INCLUDED = <<-CR
  class Object
  end

  class Reference < Object
  end

  struct Int32
  end

  class Token
  end

  module Lexing
    class Token
    end
  end

  class Reader
    include Lexing

  CR

private PICK = <<-CR
  def pick(token : %s | Int32) : Nil
      case token
      in Token then nil
      in Int32 then nil
      end
    end
  CR

private def findings(body : String) : Array(String)
  source = "#{INCLUDED}  #{body}\nend\n"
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
  Heucristic::Check::Suite.new(environment).run(sites).findings.map(&.message)
end

describe Heucristic::Check::Suite, "a name an included module and the top level both declare" do
  {
    "a declared variable" => "@kept : Token\n  def initialize : Nil\n    @kept = %s.new\n  end",
    "a return type"       => "def made : Token\n    %s.new\n  end",
    "a branch of a case"  => PICK,
    "a nilable variable"  => "@kept : Token?\n  def fill : Nil\n    @kept = %s.new\n  end",
  }.each do |place, body|
    it "takes the included one in #{place} (crystal build)" do
      findings(body % "Lexing::Token").should eq(Array(String).new)
      findings(body % "::Token").size.should eq(1)
    end
  end
end
