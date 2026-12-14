require "../../spec_helper"
require "./spec_helper"

private ROOT    = UntypedFixture::ROOT
private LIBRARY = UntypedFixture::LIBRARY
private PROJECT = UntypedFixture::PROJECT

private def surveyed(project : String) : Heucristic::Untyped::Report
  UntypedFixture.surveyed(project)
end

private def rendered(
  report : Heucristic::Untyped::Report,
  detail : Heucristic::Untyped::Detail,
  styling : Heucristic::Untyped::Styling = :plain,
) : String
  output = Heucristic::Untyped::Human.new(detail, styling)
  String.build { |io| report.render(io, output, Heucristic::Untyped::Baseline.empty) }
end

describe Heucristic::Untyped::Survey do
  it "groups unknown calls by the def or instance variable that would type them" do
    rendered(surveyed(PROJECT), :summary).should eq(<<-OUT)
      Your methods: add a return type  (3 calls)
        3  src/app.cr:10  Counter#label()

      Shards and stdlib: add a shim in shims/  (5 calls)
        4  tally.cr:6  Tally#measure()
        1  tally.cr:2  Tally.size_of(value : Int32)

      Your instance variables: declare a type  (1 call)
        Counter
          1  src/app.cr:3  @count

      4 fixes to make, covering 9 of 10 calls

      OUT
  end

  it "lists each call site under its row, in source order" do
    rendered(surveyed(PROJECT), :sites).should contain(<<-OUT)
        3  src/app.cr:10  Counter#label()
           src/app.cr:16:11
           src/app.cr:16:17
           src/app.cr:17:11
      OUT
  end

  it "is fixable only while a row the project can change remains" do
    surveyed(PROJECT).outstanding?(Heucristic::Untyped::Baseline.empty).should be_true
    surveyed("def run(tally : Tally) : Int32\n  1\nend\n")
      .outstanding?(Heucristic::Untyped::Baseline.empty).should be_false
  end

  it "lists an instance variable in the stdlib apart, as nothing the project can fix" do
    report = surveyed("def run(tally : Tally)\n  tally.total\nend\n")
    rendered(report, :summary).should contain(<<-OUT)
      Instance variables in shards and stdlib: heucristic can't type these  (1 call)
        Tally
          1  tally.cr:15  @total

      Nothing to fix in 1 call
      OUT
    report.outstanding?(Heucristic::Untyped::Baseline.empty).should be_false
  end

  it "asks for a shim, not a return type, for a def in a shard under lib/" do
    report = surveyed("def run(shard : Shard)\n  shard.size\nend\n")
    rendered(report, :summary).should contain(<<-OUT)
      Shards and stdlib: add a shim in shims/  (1 call)
        1  lib/shard/shard.cr:2  Shard#size()
      OUT
  end

  it "groups instance variables under their owner, the owner with most calls first" do
    report = surveyed(<<-CR)
      class Pair
        def initialize
          @left = Tally.size_of(1)
          @right = Tally.size_of(2)
        end

        def left
          @left
        end

        def right
          @right
        end
      end

      class Single
        def initialize
          @only = Tally.size_of(3)
        end

        def only
          @only
        end
      end

      def run(pair : Pair, single : Single)
        pair.left
        pair.left
        pair.right
        single.only
      end
      CR
    rendered(report, :summary).should contain(<<-OUT)
      Your instance variables: declare a type  (4 calls)
        Pair
          2  src/app.cr:3   @left
          1  src/app.cr:4   @right
        Single
          1  src/app.cr:18  @only
      OUT
  end

  it "colours headings, counts and locations, and dims call sites" do
    rendered(surveyed("def run(shard : Shard)\n  shard.size\nend\n"), :sites, :coloured).should eq(
      "\e[1mShards and stdlib: add a shim in shims/\e[22m  \e[2m(1 call)\e[22m\n" \
      "  \e[33m1\e[39m  \e[36mlib/shard/shard.cr:2\e[39m  Shard#size()\n" \
      "     \e[2msrc/app.cr:2:9\e[22m\n" \
      "\n" \
      "\e[1m1 fix to make, covering 1 of 1 call\e[22m\n"
    )
  end

  it "reports a file it could not read and counts none of its calls" do
    workspace = Heucristic::Index::Workspace.new
    workspace.crystal_version = SPEC_CRYSTAL
    shims = Heucristic::Index::Shims.new
    survey = Heucristic::Untyped::Survey.new(ROOT, [LIBRARY], workspace, shims)
    gone = "#{ROOT}/src/gone.cr"
    survey.add(gone, Heucristic::Disk::Unreadable.new(gone, "denied"))
    rendered(survey.report, :summary).should eq(
      "Nothing to fix in 0 calls\nskipped src/gone.cr: denied\n"
    )
  end
end
