require "../fibers"
require "../check/lint"
require "../index/event"

module Heucristic
  module Server
    class Linter
      record Auto
      record Disabled
      record Configured, executable : String

      alias Setting = Auto | Disabled | Configured

      def initialize(@events : Channel(Index::Event), @setting : Setting = Auto.new) : Nil
      end

      def configure(setting : Setting) : Nil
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

      private def executable(root : String) : String?
        setting = @setting
        case setting
        in Auto       then project_ameba(root)
        in Disabled   then nil
        in Configured then setting.executable
        end
      end

      private def project_ameba(root : String) : String?
        path = File.join(root, "bin", "ameba")
        File::Info.executable?(path) ? path : nil
      end

      private def run(executable : String, path : String, root : String) : Check::Lint::Outcome
        output = IO::Memory.new
        errors = IO::Memory.new
        status = spawn_ameba(executable, path, root, output, errors)
        return Check::Lint::Failed.new("#{executable} not found") if status.nil?

        Check::Lint.parse(output.to_s)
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
