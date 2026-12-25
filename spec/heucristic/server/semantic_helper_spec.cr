require "../../spec_helper"
require "../../../src/heucristic/index/macro_output"

private HELPER     = File.expand_path("bin/heucristic-semantic")
private FIXTURE    = File.expand_path("spec/fixtures/sites")
private EXPANSIONS = File.expand_path("spec/fixtures/expansions")

private def expanded(fixture : String = FIXTURE) : Heucristic::Index::MacroOutput
  crystal_path = IO::Memory.new
  Process.run("crystal", ["env", "CRYSTAL_PATH"], output: crystal_path)
  output = IO::Memory.new
  Process.run(
    HELPER,
    [File.join(fixture, "src/main.cr"), fixture],
    env: {"CRYSTAL_PATH" => crystal_path.to_s.strip},
    chdir: fixture,
    output: output
  )
  Heucristic::Index::MacroOutput.from_json(output.to_s)
end

describe "the semantic helper's site table" do
  if File.exists?(HELPER)
    it "points each site at the line of the def it describes" do
      output = expanded
      lines = output.source.try(&.lines) || Array(String).new
      inner = output.sites.find { |site| site.name == "inner" }

      inner.should_not be_nil
      inner.try { |site| lines[site.line - 1].should contain("def inner") }
    end

    it "records a site on the declaration line of a type or constant a macro declares" do
      output = expanded
      lines = output.source.try(&.lines) || Array(String).new
      declared = output.sites.select { |site| site.name == "settings" }
      declaring = declared.map { |site| lines[site.line - 1] }

      declaring.should contain("class ::Mail::Inner")
      declaring.any?(&.starts_with?("::Mail::HABITAT")).should be_true
      declared.map(&.expanded_line).uniq!.should eq([12])
    end

    {
      {"@seen_count", "::Slice(::Int32)", 47},
      {"@seen_rate", "::Float64", 47},
      {"@@seen_top", "::Int32", 47},
      {"@closed", "::Bool", 46},
    }.each do |name, type, line|
      it "declares #{name}, which a macro creates, where the macro is expanded" do
        output = expanded
        lines = output.source.try(&.lines) || Array(String).new
        sites = output.sites.select { |site| site.name == name && site.owner == "Tally(T)" }

        sites.map { |site| lines[site.line - 1].strip }.should eq(["#{name} : #{type}"])
        sites.map(&.expanded_line).should eq([line])
      end
    end

    it "keeps its output apart from what a macro prints" do
      expanded.source.should_not be_nil
    end

    it "loads the entry file once when a file it requires requires it back" do
      expanded.error.should be_nil
    end

    it "writes the class of a module as source" do
      lines = expanded.source.try(&.lines.map(&.strip)) || Array(String).new

      lines.should contain("alias ::CodedOrText = (Coded.class | String)")
      lines.should contain("@coded : ::Coded.class")
    end

    it "leaves a module's guess at an instance variable to the types that include it" do
      output = expanded
      owners = output.sites.select { |site| site.name == "@held" }.map(&.owner)
      owners.should eq(["Holding"])
    end

    it "keeps the body of a def that only reads an instance variable" do
      expanded.source.to_s.should contain("  def title\n    @title\n  end\n")
    end

    it "leaves out variables the index reads from the source" do
      expanded.sites.map(&.name).should_not contain("@plain")
      expanded.sites.map(&.name).should_not contain("@value")
      expanded.sites.map(&.name).should_not contain("@field")
    end

    it "writes the top-level methods a macro defines" do
      output = expanded
      lines = output.source.try(&.lines) || Array(String).new
      sites = output.sites.select(&.name.starts_with?("fetch_"))

      sites.map { |site| lines[site.line - 1] }.should eq([
        "def fetch_one(path : String) : Int32",
        "def fetch_two(path : String) : Int32",
      ])
    end

    it "says when a macro that a macro defines returns for its caller" do
      expanded.source.to_s.should contain(
        "  macro stops(code = 1)\n    return\n  end\n  macro stays(code = 1)\n    code\n  end\n"
      )
    end

    it "writes a macro that a top-level macro defines" do
      expanded.source.to_s.should contain("macro topmost(code = 1)\n  return\nend\n")
    end

    it "says which file each type is private to when two files share its name" do
      output = expanded
      lines = output.source.try(&.lines) || Array(String).new
      queries = lines.each_index.select { |index| lines[index] == "class ::Hidden::Query" }.to_a

      files = queries.map { |index| File.basename(output.private_lines[index + 1]) }
      files.sort!.should eq(["hidden_one.cr", "hidden_two.cr"])
      output.private_lines.size.should be < lines.size
    end

    it "says when a method a macro defines yields with a scope" do
      expanded.source.to_s.should contain(
        "def scoped_one(&)\n  with uninitialized ::NoReturn yield\nend\n"
      )
    end

    it "includes the module a shard's macro includes into a stdlib type" do
      lines = expanded.source.try(&.lines) || Array(String).new
      opened = lines.index("struct ::Char")

      opened.should_not be_nil
      opened.try { |index| lines[index + 1..index + 4].should contain("  include ::Shown") }
    end

    it "expands a macro called through an alias of its owner (crystal run: Slice(UInt8))" do
      found = expanded(EXPANSIONS).expansions.find { |expansion| expansion.name == "[]" }

      found.should_not be_nil
      found.try(&.source.should(contain("Slice(UInt8).new")))
    end

    it "expands a macro in a block of a class body" do
      found = expanded(EXPANSIONS).expansions.find { |expansion| expansion.name == "halting" }

      found.should_not be_nil
      found.try(&.source.lines.last?.should(eq("next")))
    end

    it "says which calls always leave, following the macros they end in" do
      found = expanded(EXPANSIONS).expansions.select { |expansion| expansion.name == "answering" }

      found.map { |expansion| {expansion.line, expansion.ending.to_s} }.sort!.should eq(
        [{36, "Leaves"}, {37, "Unsettled"}, {43, "Leaves"}]
      )
    end

    it "expands a macro called in the entry file" do
      found = expanded(EXPANSIONS).expansions.find { |expansion| expansion.name == "doubled" }

      found.should_not be_nil
      found.try(&.path.should(eq(File.join(EXPANSIONS, "src/main.cr"))))
    end

    it "expands a macro called outside any def or type, in any file of the project" do
      found = expanded(EXPANSIONS).expansions.find { |expansion| expansion.name == "tripled" }

      found.should_not be_nil
      found.try(&.source.should(eq("packed * 3")))
    end

    it "leaves out a macro that only declares something in a class body" do
      expanded(EXPANSIONS).expansions.map(&.name).should_not contain("noting")
    end
  else
    pending "needs bin/heucristic-semantic, built by script/build-semantic"
  end
end
