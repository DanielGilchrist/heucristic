require "../../spec_helper"

describe Heucristic::Server::Linter do
  fixture = File.expand_path("../../fixtures/lint", __DIR__)
  without_ameba = File.expand_path("../../fixtures/compiler", __DIR__)
  path = File.join(fixture, "src", "lint.cr")
  fake = File.expand_path("../../support/fake_compiler", __DIR__)

  it "runs the project's bin/ameba and reports its issues" do
    events = Channel(Heucristic::Index::Event).new(1)
    linter = Heucristic::Server::Linter.new(events)
    linter.start("file://#{path}", path, fixture, 1)

    event = events.receive.as(Heucristic::Index::LintFinished)
    event.uri.should eq("file://#{path}")
    event.generation.should eq(1)
    outcome = event.outcome.as(Heucristic::Check::Lint::Findings)
    outcome.issues.map(&.rule).should eq(["Style/Thing", "Lint/Other"])
    outcome.issues.map(&.severity).should eq([
      Heucristic::Check::Lint::Severity::Warning,
      Heucristic::Check::Lint::Severity::Information,
    ])
  end

  it "does nothing when the project has no bin/ameba" do
    events = Channel(Heucristic::Index::Event).new(1)
    linter = Heucristic::Server::Linter.new(events)
    linter.start("file://x", "x.cr", without_ameba, 1)

    select
    when events.receive then raise "expected no lint event"
    when timeout(200.milliseconds)
    end
  end

  it "does nothing when ameba is disabled" do
    events = Channel(Heucristic::Index::Event).new(1)
    linter = Heucristic::Server::Linter.new(events, Heucristic::Server::Linter::Disabled.new)
    linter.start("file://x", path, fixture, 1)

    select
    when events.receive then raise "expected no lint event"
    when timeout(200.milliseconds)
    end
  end

  it "runs the configured executable instead of the project's bin/ameba" do
    events = Channel(Heucristic::Index::Event).new(1)
    linter = Heucristic::Server::Linter.new(
      events,
      Heucristic::Server::Linter::Configured.new(File.join(fixture, "bin", "ameba")),
    )
    linter.start("file://#{path}", path, without_ameba, 2)

    event = events.receive.as(Heucristic::Index::LintFinished)
    event.outcome.as(Heucristic::Check::Lint::Findings).issues.size.should eq(2)
  end

  it "reports a configured executable that does not exist" do
    events = Channel(Heucristic::Index::Event).new(1)
    missing = "/nonexistent/ameba"
    setting = Heucristic::Server::Linter::Configured.new(missing)
    linter = Heucristic::Server::Linter.new(events, setting)
    linter.start("file://#{path}", path, fixture, 1)

    event = events.receive.as(Heucristic::Index::LintFinished)
    event.outcome.as(Heucristic::Check::Lint::Failed).reason.should eq("#{missing} not found")
  end

  it "reports output that is not ameba's JSON" do
    events = Channel(Heucristic::Index::Event).new(1)
    setting = Heucristic::Server::Linter::Configured.new(fake)
    linter = Heucristic::Server::Linter.new(events, setting)
    linter.start("file://#{path}", path, fixture, 1)

    event = events.receive.as(Heucristic::Index::LintFinished)
    event.outcome.should be_a(Heucristic::Check::Lint::Failed)
  end
end
