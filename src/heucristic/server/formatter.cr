require "./format_result"

module Heucristic
  module Server
    module Formatter
      extend self

      def format(executable : String, source : String) : FormatResult
        output = IO::Memory.new
        errors = IO::Memory.new
        status = spawn_format(executable, source, output, errors)
        return FormatFailed.new("#{executable} not found") if status.is_a?(FormatMissing)
        unless status.success?
          return FormatFailed.new(errors.to_s.lines.first? || "crystal tool format failed")
        end

        text = output.to_s
        text == source ? FormatUnchanged.new : FormatFormatted.new(text)
      end

      private def spawn_format(
        executable : String,
        source : String,
        output : IO::Memory,
        errors : IO::Memory,
      ) : Process::Status | FormatMissing
        Process.run(
          executable,
          ["tool", "format", "-"],
          input: IO::Memory.new(source),
          output: output,
          error: errors,
        )
      rescue File::NotFoundError
        FormatMissing.new
      end
    end
  end
end
