require "../../spec_helper"

private def untyped(args : Array(String)) : Heucristic::Cli::Untyped
  parsed = Heucristic::Cli::Main.parse(["untyped"] + args)
  raise "did not parse: #{parsed}" unless parsed.is_a?(Heucristic::Cli::Main)

  command = parsed.command
  raise "not untyped" unless command.is_a?(Heucristic::Cli::Untyped)

  command
end

describe Heucristic::Cli::Untyped do
  it "renders for people unless a format is given" do
    untyped(["--sites"]).output(IO::Memory.new).should eq(
      Heucristic::Untyped::Human.new(:sites, :plain)
    )
  end

  {"/tmp/shop" => "/tmp/shop", "/tmp/shop/" => "/tmp/shop", "/" => "/"}.each do |given, root|
    it "surveys #{root} when given #{given}" do
      untyped([given]).root.should eq(root)
    end
  end

  it "takes quickfix and github as formats" do
    untyped(["--format", "quickfix"]).output(IO::Memory.new)
      .should eq(Heucristic::Untyped::Format::Quickfix)
    untyped(["--format", "github"]).output(IO::Memory.new)
      .should eq(Heucristic::Untyped::Format::Github)
  end

  it "rejects human as a format" do
    Heucristic::Cli::Main.parse(["untyped", "--format", "human"]).should be_a(Kebab::Errors)
  end

  it "checks without a baseline by default, and against one when given" do
    untyped(Array(String).new).plan.should eq(Heucristic::Untyped::NoBaseline.new)
    untyped(["--baseline", "untyped.txt"]).plan
      .should eq(Heucristic::Untyped::AgainstBaseline.new("untyped.txt"))
  end

  it "updates the baseline only when given its path" do
    untyped(["--baseline", "untyped.txt", "--update-baseline"]).plan
      .should eq(Heucristic::Untyped::UpdateBaseline.new("untyped.txt"))
    untyped(["--update-baseline"]).plan.should be_a(Heucristic::Untyped::Misuse)
  end

  it "exits 2 when --update-baseline has no --baseline" do
    stderr = IO::Memory.new
    untyped(["--update-baseline"]).run(IO::Memory.new, stderr).should eq(2)
    stderr.to_s.should eq("heucristic untyped: --update-baseline needs --baseline PATH\n")
  end
end
