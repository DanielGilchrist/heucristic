require "../../spec_helper"

describe Heucristic::Cli::Main do
  it "parses untyped with a project and sites" do
    parsed = Heucristic::Cli::Main.parse(["untyped", "some/dir", "--sites"])
    raise "did not parse" unless parsed.is_a?(Heucristic::Cli::Main)

    command = parsed.command
    raise "not untyped" unless command.is_a?(Heucristic::Cli::Untyped)

    command.project.should eq("some/dir")
    command.sites?.should be_true
  end

  it "defaults untyped to the current directory" do
    parsed = Heucristic::Cli::Main.parse(["untyped"])
    raise "did not parse" unless parsed.is_a?(Heucristic::Cli::Main)

    parsed.command.as?(Heucristic::Cli::Untyped).try(&.project).should eq(".")
  end

  it "serves with no arguments or the --stdio editors pass" do
    Heucristic::Cli::Main.serves?(Array(String).new).should be_true
    Heucristic::Cli::Main.serves?(["--stdio"]).should be_true
    Heucristic::Cli::Main.serves?(["untyped"]).should be_false
  end

  it "rejects an unknown command" do
    Heucristic::Cli::Main.parse(["typo"]).should be_a(Kebab::Errors)
  end
end
