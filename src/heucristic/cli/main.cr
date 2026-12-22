require "kebab"
require "./serve"
require "./untyped"

module Heucristic
  module Cli
    @[Kebab::Command(
      name: "heucristic",
      summary: "A Crystal language server that does no type inference",
    )]
    struct Main
      include Kebab::Parseable

      @[Kebab::Subcommand(required: true)]
      getter command : Serve | Untyped

      def self.serves?(args : Array(String)) : Bool
        args.empty? || args == ["--stdio"]
      end

      def self.run(args : Array(String), stdout : IO, stderr : IO) : Int32
        return Serve.start if serves?(args)

        parsed = parse(args)
        case parsed
        in Main
          command = parsed.command
          case command
          in Serve   then command.run
          in Untyped then command.run(stdout, stderr)
          end
        in Kebab::Help
          stdout.puts parsed
          0
        in Kebab::Errors
          stderr.puts parsed
          2
        end
      end
    end
  end
end
