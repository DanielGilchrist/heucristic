require "../../spec_helper"
require "./spec_helper"

private def parsed(text : String) : Heucristic::Untyped::Baseline
  baseline = Heucristic::Untyped::Baseline.parse(text, "baseline")
  raise "baseline did not parse: #{baseline}" unless baseline.is_a?(Heucristic::Untyped::Baseline)

  baseline
end

private def human(
  report : Heucristic::Untyped::Report,
  baseline : Heucristic::Untyped::Baseline,
) : String
  output = Heucristic::Untyped::Human.new(:summary, :plain)
  String.build { |io| report.render(io, output, baseline) }
end

describe Heucristic::Untyped::Baseline do
  it "writes every fixable row's key sorted, and reads back the same keys" do
    report = UntypedFixture.surveyed(UntypedFixture::PROJECT)
    text = Heucristic::Untyped::Baseline.render(report.keys)
    text.should eq(<<-TEXT)
      ivar Counter @count
      return Counter#label()
      shim Tally#measure()
      shim Tally.size_of(value : Int32)

      TEXT
    parsed(text).keys.should eq(report.keys.to_set)
  end

  it "leaves out instance variables nothing in the project can fix" do
    UntypedFixture.surveyed("def run(tally : Tally)\n  tally.total\nend\n").keys.should be_empty
  end

  it "parses each kind of entry into its key" do
    text = "return Counter#label()\nshim Tally.size_of(value : Int32)\nivar A::B @x\n"
    parsed(text).keys.should eq(Set{
      Heucristic::Untyped::MissingReturn.new("Counter#label()"),
      Heucristic::Untyped::MissingShim.new("Tally.size_of(value : Int32)"),
      Heucristic::Untyped::UndeclaredIvar.new("A::B", "@x"),
    })
  end

  it "rejects a line it can't parse, naming it" do
    {
      "returns Counter#label()",
      "return",
      "ivar Counter count",
      "ivar @count",
      "return  Counter#label()",
    }.each do |line|
      Heucristic::Untyped::Baseline.parse("shim Tally#measure()\n#{line}\n", "b.txt")
        .should eq(Heucristic::Untyped::Baseline::Malformed.new("b.txt", 2, line))
    end
  end

  it "doesn't count a baselined row as outstanding, but counts a new one" do
    report = UntypedFixture.surveyed(UntypedFixture::PROJECT)
    report.outstanding?(parsed(Heucristic::Untyped::Baseline.render(report.keys))).should be_false
    missing_size_of = "return Counter#label()\nshim Tally#measure()\nivar Counter @count\n"
    report.outstanding?(parsed(missing_size_of)).should be_true
  end

  it "keeps a baselined row dim and tagged, and reports entries that no longer match" do
    report = UntypedFixture.surveyed(UntypedFixture::PROJECT)
    baseline = parsed("return Counter#label()\nreturn Gone#away()\nivar Gone @away\n")
    human(report, baseline).should eq(<<-OUT)
      Your methods: add a return type  (3 calls)
        3  src/app.cr:10  Counter#label()  baselined

      Shards and stdlib: add a shim in shims/  (5 calls)
        4  tally.cr:6  Tally#measure()
        1  tally.cr:2  Tally.size_of(value : Int32)

      Your instance variables: declare a type  (1 call)
        Counter
          1  src/app.cr:3  @count

      3 fixes to make, covering 6 of 10 calls, 1 baselined
      2 baselined rows are fixed, run --update-baseline to drop them

      OUT
  end

  it "says nothing is left to fix when every row is baselined" do
    report = UntypedFixture.surveyed("def run(shard : Shard)\n  shard.size\nend\n")
    human(report, parsed("shim Shard#size()\nshim Gone#away()\n")).should end_with(
      "Nothing to fix in 1 call, 1 baselined\n" \
      "1 baselined row is fixed, run --update-baseline to drop it\n"
    )
  end

  it "dims a baselined row when coloured" do
    report = UntypedFixture.surveyed("def run(shard : Shard)\n  shard.size\nend\n")
    output = Heucristic::Untyped::Human.new(:summary, :coloured)
    String.build { |io| report.render(io, output, parsed("shim Shard#size()\n")) }.should contain(
      "  \e[2m1\e[22m  \e[2mlib/shard/shard.cr:2\e[22m  \e[2mShard#size()  baselined\e[22m\n"
    )
  end
end

describe "Heucristic::Untyped::Baseline.load" do
  it "treats a missing file as an empty baseline" do
    loaded = Heucristic::Untyped::Baseline.load("/nonexistent/heucristic/untyped.txt")
    raise "not a baseline: #{loaded}" unless loaded.is_a?(Heucristic::Untyped::Baseline)

    loaded.keys.should be_empty
  end

  it "fails on a path it can't read" do
    Heucristic::Untyped::Baseline.load(__DIR__).should be_a(Heucristic::Disk::Unreadable)
  end
end
