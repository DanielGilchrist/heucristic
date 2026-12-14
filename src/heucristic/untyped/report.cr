require "../disk"
require "./detail"
require "./gap"

module Heucristic
  module Untyped
    class Report
      getter gaps : Array(Gap)

      def initialize(
        @root : String,
        @libraries : Array(String),
        @calls : Int32,
        @gaps : Array(Gap),
        @unreadable : Array(Disk::Unreadable),
      ) : Nil
      end

      def fixable? : Bool
        @gaps.any?(&.section(@root).fixable?)
      end

      def render(io : IO, detail : Detail) : Nil
        by_section = @gaps.group_by(&.section(@root))
        Section.each do |section|
          gaps = by_section[section]?
          next unless gaps

          io.puts section.heading
          width = gaps.max_of(&.label.size)
          gaps.sort_by { |gap| {-gap.sites.size, gap.label} }.each do |gap|
            render_gap(io, gap, width, detail)
          end
          io.puts
        end
        unknown = @gaps.select(&.section(@root).fixable?).sum(&.sites.size)
        io.puts "#{unknown} of #{@calls} calls are unknown because of the rows above"
        @unreadable.each { |file| io.puts "skipped #{shown(file.path)}: #{file.reason}" }
      end

      private def render_gap(io : IO, gap : Gap, width : Int32, detail : Detail) : Nil
        place = gap.place
        io << "  " << gap.sites.size.to_s.rjust(5) << "  " << gap.label.ljust(width)
        io << "  " << shown(place.path) << ':' << place.line << '\n'
        return if detail.summary?

        gap.sites.sort_by { |site| {site.path, site.line, site.column} }.each do |site|
          io << "         " << shown(site.path) << ':' << site.line << ':' << site.column << '\n'
        end
      end

      private def shown(path : String) : String
        base = ([@root] + @libraries).find { |root| path.starts_with?(root + "/") }
        base ? path[(base.size + 1)..] : path
      end
    end
  end
end
