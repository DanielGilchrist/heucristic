require "kebab"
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

      def run(stdout : IO, stderr : IO) : Int32
        root = File.expand_path(project)
        case (report = Heucristic::Untyped::Survey.of(root))
        in Heucristic::Untyped::Unavailable
          stderr.puts "heucristic untyped: #{report.reason}"
          2
        in Heucristic::Untyped::Report
          report.render(stdout, detail)
          report.fixable? ? 1 : 0
        end
      end

      private def detail : Heucristic::Untyped::Detail
        sites? ? Heucristic::Untyped::Detail::Sites : Heucristic::Untyped::Detail::Summary
      end
    end
  end
end
