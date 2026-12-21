require "../../spec_helper"
require "file_utils"

private FILLER_COUNT = 60

private def write_shim(root : String, name : String, return_type : String) : Nil
  File.write(File.join(root, name), <<-CR)
    class Greeter
      def greet(name : String) : #{return_type}
      end
    end
    CR
end

private def finished_shims(roots : Array(String)) : Array(Heucristic::Index::File)
  events = Channel(Heucristic::Index::Event).new(256)
  Heucristic::Index::Loader.load(Array(String).new, roots, SPEC_CRYSTAL, events)
  loop do
    event = events.receive
    return event.shims if event.is_a?(Heucristic::Index::Finished)
  end
end

private def unannotated_greet : Heucristic::Index::Def
  source = "class Greeter\n  def greet(name : String)\n  end\nend\n"
  tree = Heucristic::Syntax.parse(source, "greeter.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  file = Heucristic::Index::Collector.collect(
    "greeter.cr", Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL
  )
  file.defs.find!(&.name.==("greet"))
end

describe Heucristic::Index::Loader do
  it "hands shims over in root order so a later root wins by identity" do
    base = File.join(Dir.tempdir, "heucristic-spec-loader-#{Process.pid}")
    embedded = File.join(base, "embedded")
    project = File.join(base, "project")
    Dir.mkdir_p(embedded)
    Dir.mkdir_p(project)
    begin
      FILLER_COUNT.times { |index| write_shim(embedded, "filler_#{index}.cr", "Int32") }
      write_shim(project, "greeter.cr", "String")

      20.times do
        shims = Heucristic::Index::Shims.new
        shims.replace_all(finished_shims([embedded, project]))
        shims.find(unannotated_greet).try(&.return_type.to_s).should eq("String")
      end
    ensure
      FileUtils.rm_rf(base)
    end
  end

  it "skips a shard's specs, which no program requires" do
    loader = Heucristic::Index::Loader
    project = "/work/app"
    loader.shard_spec?("/work/app/lib/avram/spec/support/helper.cr", project).should be_true
    loader.shard_spec?("/work/app/lib/avram/src/avram/spec.cr", project).should be_false
    loader.shard_spec?("/work/app/spec/app_spec.cr", project).should be_false
    loader.shard_spec?("/work/app/lib/spec/src/spec.cr", project).should be_false
    loader.shard_spec?("/work/app/lib/avram/spec/x.cr", nil).should be_false
  end

  it "sends once every project file is in, even one that does not parse, before the rest" do
    base = File.join(Dir.tempdir, "heucristic-spec-loader-first-#{Process.pid}")
    project = File.join(base, "project")
    stdlib = File.join(base, "stdlib")
    Dir.mkdir_p(File.join(project, "src"))
    Dir.mkdir_p(File.join(project, "lib", "shard"))
    Dir.mkdir_p(stdlib)
    begin
      File.write(File.join(project, "src", "app.cr"), "class App\nend\n")
      File.write(File.join(project, "src", "broken.cr"), "class Broken\n")
      File.write(File.join(project, "lib", "shard", "shard.cr"), "class Shard\nend\n")
      Dir.mkdir_p(File.join(project, "lib", "shard", "spec"))
      File.write(File.join(project, "lib", "shard", "spec", "helper.cr"), "module Helper\nend\n")
      File.write(File.join(stdlib, "string.cr"), "class String\nend\n")

      events = Channel(Heucristic::Index::Event).new(256)
      Heucristic::Index::Loader.load([project, stdlib], Array(String).new, SPEC_CRYSTAL, events)
      received = Array(Heucristic::Index::Event).new
      loop do
        event = events.receive
        received << event
        break if event.is_a?(Heucristic::Index::Finished)
      end

      first = received.index!(&.is_a?(Heucristic::Index::ProjectIndexed))
      received.index!(&.is_a?(Heucristic::Index::Finished)).should be > first
      partial = received.compact_map(&.as?(Heucristic::Index::ProjectIndexed)).first
      partial.files.map { |file| File.basename(file.path) }.should contain("app.cr")
      finished = received.compact_map(&.as?(Heucristic::Index::Finished)).first
      names = finished.files.map { |file| File.basename(file.path) }.sort!
      names.should eq(["app.cr", "shard.cr", "string.cr"])
    ensure
      FileUtils.rm_rf(base)
    end
  end
end
