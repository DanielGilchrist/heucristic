require "lsprotocol"
require "./uri"

module Heucristic
  module Server
    module Unsure
      SHOWN = 3

      def self.message(places : Array(LSProtocol::Location), root : String) : String?
        return if places.empty?

        listed = places.first(SHOWN).map { |place| shown(place, root) }
        rest = places.size - listed.size
        listed << "#{rest} more" if rest > 0
        left = places.size == 1 ? "1 call was" : "#{places.size} calls were"
        "#{left} left alone because the receiver has no known type: #{listed.join(", ")}"
      end

      private def self.shown(place : LSProtocol::Location, root : String) : String
        path = Uri.to_path(place.uri.to_s)
        written = path.is_a?(String) ? path.lchop("#{root}/") : place.uri.to_s
        "#{written}:#{place.range.start.line + 1}"
      end
    end
  end
end
