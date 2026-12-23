require "lsprotocol"

module Heucristic
  module Server
    record Place, uri : String, line : UInt32, character : UInt32 do
      def self.of(location : LSProtocol::Location) : Place
        start = location.range.start
        new(location.uri.to_s, start.line, start.character)
      end
    end
  end
end
