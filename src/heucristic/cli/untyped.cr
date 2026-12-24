require "kebab"
require "../disk"
require "../untyped/baseline"
require "../untyped/format"
require "../untyped/human"
require "../untyped/misuse"
require "../untyped/output"
require "../untyped/plan"
require "../untyped/survey"

module Heucristic
  module Cli
    @[Kebab::Command(
      summary: "List calls heucristic cannot type, grouped by the return type, shim or " \
               "declaration that would fix them",
    )]
    struct Untyped
      include Kebab::Parseable

      @[Kebab::Argument(description: "Project root, the directory with shard.yml")]
      getter project : String = "."

      @[Kebab::Option(description: "List every call site under each row")]
      getter? sites : Bool = false

      @[Kebab::Option(
        description: "Print one line per fixable row, for an editor's quickfix list (quickfix) " \
                     "or GitHub Actions (github)",
      )]
      getter format : Heucristic::Untyped::Format? = nil

      @[Kebab::Option(description: "Rows listed in this file don't fail the run")]
      getter baseline : String? = nil

      @[Kebab::Option(description: "Write every fixable row to the --baseline file")]
      getter? update_baseline : Bool = false

      def run(stdout : IO, stderr : IO) : Int32
        chosen = plan
        case chosen
        in Heucristic::Untyped::Misuse
          stderr.puts "heucristic untyped: #{chosen.message}"
          2
        in Heucristic::Untyped::NoBaseline
          check(Heucristic::Untyped::Baseline.empty, stdout, stderr)
        in Heucristic::Untyped::AgainstBaseline
          loaded = Heucristic::Untyped::Baseline.load(chosen.path)
          case loaded
          in Heucristic::Untyped::Baseline then check(loaded, stdout, stderr)
          in Heucristic::Untyped::Baseline::Malformed
            stderr.puts "heucristic untyped: #{loaded.path}:#{loaded.line}: " \
                        "not a baseline entry: #{loaded.text.inspect}"
            2
          in Disk::Unreadable
            stderr.puts "heucristic untyped: can't read #{loaded.path}: #{loaded.reason}"
            2
          end
        in Heucristic::Untyped::UpdateBaseline
          update(chosen.path, stdout, stderr)
        end
      end

      def plan : Heucristic::Untyped::Plan | Heucristic::Untyped::Misuse
        path = baseline
        return Heucristic::Untyped::NoBaseline.new if path.nil? && !update_baseline?
        if path.nil?
          return Heucristic::Untyped::Misuse.new("--update-baseline needs --baseline PATH")
        end
        return Heucristic::Untyped::UpdateBaseline.new(path) if update_baseline?

        Heucristic::Untyped::AgainstBaseline.new(path)
      end

      def output(stdout : IO) : Heucristic::Untyped::Output
        format || Heucristic::Untyped::Human.new(detail, Heucristic::Untyped::Styling.of(stdout))
      end

      def root : String
        expanded = Path[project].expand
        (expanded.parent / expanded.basename).to_s
      end

      private def check(baseline : Heucristic::Untyped::Baseline, stdout : IO, stderr : IO) : Int32
        report = Heucristic::Untyped::Survey.of(root)
        case report
        in Heucristic::Untyped::Unavailable
          stderr.puts "heucristic untyped: #{report.reason}"
          2
        in Heucristic::Untyped::Report
          report.render(stdout, output(stdout), baseline)
          report.outstanding?(baseline) ? 1 : 0
        end
      end

      private def update(path : String, stdout : IO, stderr : IO) : Int32
        report = Heucristic::Untyped::Survey.of(root)
        case report
        in Heucristic::Untyped::Unavailable
          stderr.puts "heucristic untyped: #{report.reason}"
          2
        in Heucristic::Untyped::Report
          keys = report.keys
          if (failed = Disk.write(path, Heucristic::Untyped::Baseline.render(keys)))
            stderr.puts "heucristic untyped: can't write #{failed.path}: #{failed.reason}"
            return 2
          end
          stdout.puts "wrote #{keys.uniq.size} rows to #{path}"
          0
        end
      end

      private def detail : Heucristic::Untyped::Detail
        sites? ? Heucristic::Untyped::Detail::Sites : Heucristic::Untyped::Detail::Summary
      end
    end
  end
end
