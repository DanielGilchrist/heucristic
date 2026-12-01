module Heucristic
  module Server
    module Fixer
      extend self

      record Fixed, text : String
      record Unchanged
      record Failed, reason : String
      record Missing

      alias Result = Fixed | Unchanged | Failed

      def fix(executable : String, root : String, source : String) : Result
        path = File.tempname("heucristic-fix", ".cr")
        File.write(path, source)
        status = spawn_fix(executable, root, path)
        return Failed.new("#{executable} not found") if status.is_a?(Missing)

        fixed = File.read(path)
        fixed == source ? Unchanged.new : Fixed.new(fixed)
      ensure
        File.delete(path) if path && File.exists?(path)
      end

      private def spawn_fix(
        executable : String,
        root : String,
        path : String,
      ) : Process::Status | Missing
        Process.run(
          executable,
          ["--fix", path],
          chdir: root,
          output: Process::Redirect::Close,
          error: Process::Redirect::Close,
        )
      rescue File::NotFoundError
        Missing.new
      end
    end
  end
end
