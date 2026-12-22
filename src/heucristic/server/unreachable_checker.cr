require "../check/unreachable_outcome"
require "../check/unreachable_parser"
require "../fibers"
require "../index/event"
require "./entry_file"
require "set"

module Heucristic
  module Server
    class UnreachableChecker
      def initialize(
        @events : Channel(Index::Event),
        @enabled : Bool = false,
        @defines : Array(String) = Array(String).new,
      ) : Nil
      end

      def configure(enabled : Bool, defines : Array(String)) : Nil
        @enabled = enabled
        @defines = defines
      end

      def start(root : String, executable : String, generation : Int32) : Nil
        return unless @enabled

        events = @events
        Fibers.detach(:unreachable) do
          events.send(Index::UnreachableFinished.new(generation, root, run(executable, root)))
        end
      end

      private def run(executable : String, root : String) : Check::UnreachableOutcome
        mains = EntryFile.mains(root)
        case mains
        in EntryFile::Missing
          Check::UnreachableFailed.new(mains.reason)
        in Array(String)
          shared(executable, root, mains)
        end
      end

      private def shared(
        executable : String,
        root : String,
        mains : Array(String),
      ) : Check::UnreachableOutcome
        runs = Array({Set(String), Array(Check::UnreachableFinding)}).new(mains.size)
        mains.each do |main|
          outcome = run_main(executable, root, main)
          return outcome if outcome.is_a?(Check::UnreachableFailed)

          deps = dependencies(executable, root, main)
          return Check::UnreachableFailed.new("could not list the files of #{main}") unless deps

          runs << {deps, outcome.findings}
        end
        candidates = runs.flat_map { |_, findings| findings }.uniq!
        kept = candidates.select do |finding|
          path = File.expand_path(finding.path, root)
          runs.all? { |deps, findings| !deps.includes?(path) || findings.includes?(finding) }
        end
        Check::UnreachableFindings.new(kept)
      end

      private def run_main(
        executable : String,
        root : String,
        main : String,
      ) : Check::UnreachableOutcome
        output = IO::Memory.new
        errors = IO::Memory.new
        status = spawn_unreachable(executable, root, main, output, errors)
        return Check::UnreachableFailed.new("#{executable} not found") if status.nil?

        Check::UnreachableParser.parse(output.to_s)
      end

      private def dependencies(executable : String, root : String, main : String) : Set(String)?
        output = IO::Memory.new
        status = Process.run(
          executable,
          ["tool", "dependencies", "-f", "flat"] + @defines.map { |flag| "-D#{flag}" } + [main],
          chdir: root,
          output: output,
          error: Process::Redirect::Close,
        )
        return unless status.success?

        output.to_s.lines.reject(&.empty?).map { |line| File.expand_path(line, root) }.to_set
      rescue File::NotFoundError
        nil
      end

      private def spawn_unreachable(
        executable : String,
        root : String,
        entry : String,
        output : IO::Memory,
        errors : IO::Memory,
      ) : Process::Status?
        Process.run(
          executable,
          ["tool", "unreachable"] + @defines.map { |flag| "-D#{flag}" } + [entry],
          chdir: root,
          output: output,
          error: errors,
        )
      rescue File::NotFoundError
        nil
      end
    end
  end
end
