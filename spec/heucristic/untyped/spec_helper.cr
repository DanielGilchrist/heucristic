require "../../spec_helper"

module UntypedFixture
  ROOT    = "/project"
  LIBRARY = "/stdlib"

  PROJECT = <<-CR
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

  LIBRARY_SOURCE = <<-CR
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

  SHARD_SOURCE = <<-CR
    class Shard
      def size
        1
      end
    end
    CR

  def self.surveyed(project : String, file : String = "src/app.cr") : Heucristic::Untyped::Report
    workspace = Heucristic::Index::Workspace.new
    workspace.crystal_version = SPEC_CRYSTAL
    {
      "#{ROOT}/#{file}"            => project,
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
    survey.add("#{ROOT}/#{file}", project)
    survey.report
  end
end
