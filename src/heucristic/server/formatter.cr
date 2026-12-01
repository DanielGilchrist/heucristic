module Heucristic
  module Server
    module Formatter
      extend self

      record Formatted, text : String
      record Unchanged
      record Failed, reason : String

      alias Result = Formatted | Unchanged | Failed

      record Missing

      def format(executable : String, source : String) : Result
        output = IO::Memory.new
        errors = IO::Memory.new
        status = spawn_format(executable, source, output, errors)
        return Failed.new("#{executable} not found") if status.is_a?(Missing)
        unless status.success?
          return Failed.new(errors.to_s.lines.first? || "crystal tool format failed")
        end

        text = output.to_s
        text == source ? Unchanged.new : Formatted.new(text)
      end

      private def spawn_format(
        executable : String,
        source : String,
        output : IO::Memory,
        errors : IO::Memory,
      ) : Process::Status | Missing
        Process.run(
          executable,
          ["tool", "format", "-"],
          input: IO::Memory.new(source),
          output: output,
          error: errors,
        )
      rescue File::NotFoundError
        Missing.new
      end
    end
  end
end
