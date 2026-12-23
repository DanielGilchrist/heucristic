require "../../spec_helper"
require "./spec_helper"

private def machine(
  report : Heucristic::Untyped::Report,
  format : Heucristic::Untyped::Format,
  baseline : Heucristic::Untyped::Baseline = Heucristic::Untyped::Baseline.empty,
) : String
  String.build { |io| report.render(io, format, baseline) }
end

describe Heucristic::Untyped::Annotations do
  it "writes one quickfix line per fixable row at its declaration, in the human order" do
    machine(UntypedFixture.surveyed(UntypedFixture::PROJECT), :quickfix).should eq(<<-OUT)
      src/app.cr:10:7: Counter#label has no return type (3 calls)
      /stdlib/tally.cr:6:7: Tally#measure has no return type: add a shim in shims/ (4 calls)
      /stdlib/tally.cr:2:12: Tally.size_of has no return type: add a shim in shims/ (1 call)
      src/app.cr:3:5: @count in Counter needs a declared type (1 call)

      OUT
  end

  it "keeps a shard's path relative to the project in quickfix" do
    report = UntypedFixture.surveyed("def run(shard : Shard)\n  shard.size\nend\n")
    machine(report, :quickfix).should eq(
      "lib/shard/shard.cr:2:7: Shard#size has no return type: add a shim in shims/ (1 call)\n"
    )
  end

  it "writes a GitHub error per fixable row, a shim row at its first call site in the project" do
    machine(UntypedFixture.surveyed(UntypedFixture::PROJECT), :github).should eq(
      "::error file=src/app.cr,line=10,col=7::Counter#label has no return type (3 calls)\n" \
      "::error file=src/app.cr,line=19,col=9::Tally#measure has no return type: " \
      "add a shim in shims/ (4 calls, defined at tally.cr:6)\n" \
      "::error file=src/app.cr,line=3,col=20::Tally.size_of has no return type: " \
      "add a shim in shims/ (1 call, defined at tally.cr:2)\n" \
      "::error file=src/app.cr,line=3,col=5::@count in Counter needs a declared type (1 call)\n"
    )
  end

  it "reports a shard's shim row at the call site, not under lib/" do
    report = UntypedFixture.surveyed("def run(shard : Shard)\n  shard.size\nend\n")
    machine(report, :github).should eq(
      "::error file=src/app.cr,line=2,col=9::Shard#size has no return type: add a shim in shims/ " \
      "(1 call, defined at lib/shard/shard.cr:2)\n"
    )
  end

  it "escapes the file property and the message" do
    report = UntypedFixture.surveyed(<<-CR, "src/a,b:c.cr")
      class Money
        def %(other : Int32)
          1
        end
      end

      def run(money : Money)
        money % 2
      end
      CR
    machine(report, :github).should eq(
      "::error file=src/a%2Cb%3Ac.cr,line=2,col=7::Money#%25 has no return type (1 call)\n"
    )
  end

  it "leaves out instance variables nothing in the project can fix" do
    report = UntypedFixture.surveyed("def run(tally : Tally)\n  tally.total\nend\n")
    machine(report, :github).should eq("")
    machine(report, :quickfix).should eq("")
  end

  it "leaves out baselined rows" do
    report = UntypedFixture.surveyed(UntypedFixture::PROJECT)
    baseline = Heucristic::Untyped::Baseline.parse(
      "shim Tally#measure()\nshim Tally.size_of(value : Int32)\nivar Counter @count\n", "baseline"
    )
    raise "baseline did not parse" unless baseline.is_a?(Heucristic::Untyped::Baseline)

    machine(report, :quickfix, baseline).should eq(
      "src/app.cr:10:7: Counter#label has no return type (3 calls)\n"
    )
    machine(report, :github, baseline).should eq(
      "::error file=src/app.cr,line=10,col=7::Counter#label has no return type (3 calls)\n"
    )
  end
end

describe Heucristic::Untyped::Escape do
  it "escapes percent, carriage return and line feed in a message" do
    Heucristic::Untyped::Escape.message("50% a\r\nb: c, d").should eq("50%25 a%0D%0Ab: c, d")
  end

  it "also escapes colons and commas in a field" do
    Heucristic::Untyped::Escape.field("50% a\r\nb: c, d").should eq("50%25 a%0D%0Ab%3A c%2C d")
  end
end
