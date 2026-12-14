require "kebab"
require "../server/loop"

module Heucristic
  module Cli
    @[Kebab::Command(summary: "Run the language server over stdio (the default)")]
    struct Serve
      include Kebab::Parseable

      @[Kebab::Option(
        description: "Accepted for editors that pass it; stdio is the only transport",
      )]
      getter? stdio : Bool = false

      def self.start : Int32
        Server::Loop.new(STDIN, STDOUT).run
        0
      end

      def run : Int32
        Serve.start
      end
    end
  end
end
