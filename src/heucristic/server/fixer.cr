require "./fix_result"

module Heucristic
  module Server
    module Fixer
      extend self

      def fix(executable : String, root : String, source : String) : FixResult
        path = File.tempname("heucristic-fix", ".cr")
        File.write(path, source)
        status = spawn_fix(executable, root, path)
        return FixFailed.new("#{executable} not found") if status.is_a?(FixMissing)

        fixed = File.read(path)
        fixed == source ? FixUnchanged.new : FixApplied.new(fixed)
      ensure
        File.delete(path) if path && File.exists?(path)
      end

      private def spawn_fix(
        executable : String,
        root : String,
        path : String,
      ) : Process::Status | FixMissing
        Process.run(
          executable,
          ["--fix", path],
          chdir: root,
          output: Process::Redirect::Close,
          error: Process::Redirect::Close,
        )
      rescue File::NotFoundError
        FixMissing.new
      end
    end
  end
end
