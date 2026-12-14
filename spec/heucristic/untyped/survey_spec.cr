require "../../spec_helper"

private ROOT    = "/project"
private LIBRARY = "/stdlib"

private PROJECT = <<-CR
  class Counter
    def initialize
      @count = Tally.size_of(1)
    end

    def count
      @count
    end

    def label
      "c"
    end
  end

  def run(counter : Counter, tally : Tally)
    counter.label.size
    counter.label
    counter.count
    tally.measure
    wrap(tally.measure)
    same(tally.measure)
  end

  def same(value : T) : T forall T
    value
  end

  def wrap(value : T) : Array(T) forall T
    [value]
  end
  CR

private LIBRARY_SOURCE = <<-CR
  class Tally
    def self.size_of(value : Int32)
      value
    end

    def measure
      1
    end

    def total
      @total
    end

    def initialize
      @total = measure
    end
  end
  CR

private SHARD_SOURCE = <<-CR
  class Shard
    def size
      1
    end
  end
  CR

private def surveyed(project : String) : Heucristic::Untyped::Report
  workspace = Heucristic::Index::Workspace.new
  workspace.crystal_version = SPEC_CRYSTAL
  {
    "#{ROOT}/src/app.cr"         => project,
    "#{LIBRARY}/tally.cr"        => LIBRARY_SOURCE,
    "#{ROOT}/lib/shard/shard.cr" => SHARD_SOURCE,
  }.each do |path, source|
    tree = Heucristic::Syntax.parse(source, path)
    raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

    text = Heucristic::Document::Text.new(source)
    workspace.update(Heucristic::Index::Collector.collect(path, text, tree, SPEC_CRYSTAL))
  end
  survey = Heucristic::Untyped::Survey.new(
    ROOT, [LIBRARY], workspace, Heucristic::Index::Shims.new
  )
  survey.add("#{ROOT}/src/app.cr", project)
  survey.report
end

private def rendered(
  report : Heucristic::Untyped::Report,
  detail : Heucristic::Untyped::Detail,
) : String
  String.build { |io| report.render(io, detail) }
end

describe Heucristic::Untyped::Survey do
  it "groups unknown calls by the def or instance variable that would type them" do
    rendered(surveyed(PROJECT), :summary).should eq(<<-OUT)
      Your code: add a return type
            3  Counter#label()  src/app.cr:10

      Shards and the stdlib: add a shim in shims/ (see README, Project shims)
            4  Tally#measure()               tally.cr:6
            1  Tally.size_of(value : Int32)  tally.cr:2

      Instance variables: declare a type
            1  @count in Counter  src/app.cr:3

      9 of 10 calls are unknown because of the rows above

      OUT
  end

  it "lists each call site under its row, in source order" do
    rendered(surveyed(PROJECT), :sites).should contain(<<-OUT)
            3  Counter#label()  src/app.cr:10
               src/app.cr:16:11
               src/app.cr:16:17
               src/app.cr:17:11
      OUT
  end

  it "is fixable only while a row the project can change remains" do
    surveyed(PROJECT).fixable?.should be_true
    surveyed("def run(tally : Tally) : Int32\n  1\nend\n").fixable?.should be_false
  end

  it "lists an instance variable in the stdlib apart, as nothing the project can fix" do
    report = surveyed("def run(tally : Tally)\n  tally.total\nend\n")
    rendered(report, :summary).should contain(<<-OUT)
      Instance variables in shards or the stdlib: heucristic cannot type these
            1  @total in Tally  tally.cr:15
      OUT
    report.fixable?.should be_false
  end

  it "asks for a shim, not a return type, for a def in a shard under lib/" do
    report = surveyed("def run(shard : Shard)\n  shard.size\nend\n")
    rendered(report, :summary).should contain(<<-OUT)
      Shards and the stdlib: add a shim in shims/ (see README, Project shims)
            1  Shard#size()  lib/shard/shard.cr:2
      OUT
  end

  it "reports a file it could not read and counts none of its calls" do
    workspace = Heucristic::Index::Workspace.new
    workspace.crystal_version = SPEC_CRYSTAL
    shims = Heucristic::Index::Shims.new
    survey = Heucristic::Untyped::Survey.new(ROOT, [LIBRARY], workspace, shims)
    gone = "#{ROOT}/src/gone.cr"
    survey.add(gone, Heucristic::Disk::Unreadable.new(gone, "denied"))
    rendered(survey.report, :summary).should eq(
      "0 of 0 calls are unknown because of the rows above\nskipped src/gone.cr: denied\n"
    )
  end
end
