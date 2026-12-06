require "../fibers"
require "../check/lint_outcome"
require "../check/lint_parser"
require "../index/event"
require "./linter_auto"
require "./linter_configured"
require "./linter_disabled"
require "./linter_setting"

module Heucristic
  module Server
    class Linter
      def initialize(
        @events : Channel(Index::Event),
        @setting : LinterSetting = LinterAuto.new,
      ) : Nil
      end

      def configure(setting : LinterSetting) : Nil
        @setting = setting
      end

      def start(uri : String, path : String, root : String, generation : Int32) : Nil
        executable = executable(root)
        return unless executable

        events = @events
        Fibers.detach(:lint) do
          events.send(Index::LintFinished.new(uri, generation, run(executable, path, root)))
        end
      end

      def executable(root : String) : String?
        setting = @setting
        case setting
        in LinterAuto       then project_ameba(root)
        in LinterDisabled   then nil
        in LinterConfigured then setting.executable
        end
      end

      private def project_ameba(root : String) : String?
        path = File.join(root, "bin", "ameba")
        File::Info.executable?(path) ? path : nil
      end

      private def run(executable : String, path : String, root : String) : Check::LintOutcome
        output = IO::Memory.new
        errors = IO::Memory.new
        status = spawn_ameba(executable, path, root, output, errors)
        return Check::LintFailed.new("#{executable} not found") if status.nil?

        Check::LintParser.parse(output.to_s)
      end

      private def spawn_ameba(
        executable : String,
        path : String,
        root : String,
        output : IO::Memory,
        errors : IO::Memory,
      ) : Process::Status?
        Process.run(
          executable,
          ["--format", "json", path],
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
