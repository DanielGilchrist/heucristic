require "lsprotocol"
require "../document/text"
require "./rename_spot"

module Heucristic
  module Server
    record Preview, text : Document::Text, places : Array({RenameSpot, Document::Point}) do
      def self.of(text : Document::Text, spots : Array(RenameSpot), new_name : String) : Preview
        placed = spots.compact_map do |spot|
          from = text.offset(spot.location.range.start)
          to = text.offset(spot.location.range.end)
          {spot, from, to} if from.is_a?(Int32) && to.is_a?(Int32)
        end
        placed.uniq! { |_, from| from }
        placed.sort_by! { |_, from| from }

        starts = Array({RenameSpot, Int32}).new(placed.size)
        bytes = text.source.to_slice
        copied = 0
        source = String.build(bytes.size) do |io|
          size = 0
          placed.each do |spot, start, stop|
            written = spot.form.written(new_name)
            io.write(bytes[copied, start - copied])
            size += start - copied
            starts << {spot, size}
            io << written
            size += written.bytesize
            copied = stop
          end
          io.write(bytes[copied, bytes.size - copied])
        end
        renamed = Document::Text.new(source)
        places = starts.compact_map do |spot, offset|
          point = renamed.point_at(offset)
          {spot, point} if point.is_a?(Document::Point)
        end
        new(renamed, places)
      end
    end
  end
end
