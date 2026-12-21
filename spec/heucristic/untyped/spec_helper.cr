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
    survey = Heucristic::Untyped::Survey.new(
      ROOT, [LIBRARY], indexed(project, file), Heucristic::Index::Shims.new
    )
    survey.add("#{ROOT}/#{file}", project)
    survey.report
  end

  def self.inline(project : String) : Array({Int32, String})
    path = "#{ROOT}/src/app.cr"
    workspace = indexed(project, "src/app.cr")
    types = Heucristic::Resolve::Types.new(workspace)
    methods = Heucristic::Resolve::Methods.new(workspace, types)
    receiver = Heucristic::Resolve::Receiver.new(
      workspace, Heucristic::Index::Shims.new, types, methods
    )
    text = Heucristic::Document::Text.new(project)
    sites = Heucristic::Index::Sites.of(path, text, parsed(project, path), SPEC_CRYSTAL)
    roots = Heucristic::Untyped::Roots.new(ROOT, [LIBRARY])
    Heucristic::Untyped::Inline.new(receiver, roots).findings(sites).map do |finding|
      {finding.span.start_line.to_i + 1, finding.message}
    end
  end

  private def self.parsed(source : String, path : String) : Crystal::ASTNode
    tree = Heucristic::Syntax.parse(source, path)
    raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

    tree
  end

  private def self.indexed(project : String, file : String) : Heucristic::Index::Workspace
    workspace = Heucristic::Index::Workspace.new
    workspace.crystal_version = SPEC_CRYSTAL
    {
      "#{ROOT}/#{file}"            => project,
      "#{LIBRARY}/tally.cr"        => LIBRARY_SOURCE,
      "#{ROOT}/lib/shard/shard.cr" => SHARD_SOURCE,
    }.each do |path, source|
      text = Heucristic::Document::Text.new(source)
      tree = parsed(source, path)
      workspace.update(Heucristic::Index::Collector.collect(path, text, tree, SPEC_CRYSTAL))
    end
    workspace
  end
end
