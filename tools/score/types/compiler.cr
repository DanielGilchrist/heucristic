require "json"
require "../../../src/heucristic/crystal_env"
require "../../compiler_types/output"

module Score
  module Types
    module Compiler
      extend self

      record Failed, reason : String

      def output(
        root : String,
        main : String,
        defines : Array(String),
      ) : CompilerTypes::Output | Failed
        tool = File.join(File.dirname(Process.executable_path || "bin/score"), "compiler-types")
        unless File.exists?(tool)
          return Failed.new("#{tool} is not built; run script/build-compiler-types")
        end

        environment = environment()
        return environment if environment.is_a?(Failed)

        output = IO::Memory.new
        errors = IO::Memory.new
        arguments = [File.join(root, main), root] + defines.map { |flag| "-D#{flag}" }
        status = Process.run(
          tool, arguments, env: environment, output: output, error: errors, chdir: root
        )
        return Failed.new(errors.to_s.strip) unless status.success?

        decode(output.to_s)
      end

      private def environment : Hash(String, String) | Failed
        crystal_path = Heucristic::CrystalEnv.crystal_path
        if crystal_path.is_a?(Heucristic::CrystalEnv::Unavailable)
          return Failed.new(crystal_path.reason)
        end

        library_path = Heucristic::CrystalEnv.library_path
        if library_path.is_a?(Heucristic::CrystalEnv::Unavailable)
          return Failed.new(library_path.reason)
        end

        {"CRYSTAL_PATH" => crystal_path, "CRYSTAL_LIBRARY_PATH" => library_path}
      end

      private def decode(output : String) : CompilerTypes::Output | Failed
        CompilerTypes::Output.from_json(output)
      rescue error : JSON::ParseException
        Failed.new(error.message || "unreadable output")
      end
    end
  end
end
