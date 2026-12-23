require "../disk"
require "./baseline"
require "./counted"
require "./detail"
require "./gap"
require "./key"
require "./order"
require "./roots"
require "./section"
require "./styling"

module Heucristic
  module Untyped
    class Printer
      private record Columns, count : Int32, location : Int32

      def initialize(
        @io : IO,
        @detail : Detail,
        @styling : Styling,
        @roots : Roots,
        @baseline : Baseline,
      ) : Nil
      end

      def section(section : Section, gaps : Array(Gap)) : Nil
        @io << paint(section.heading, :heading) << "  "
        @io << paint("(#{Counted.of(gaps.sum(&.calls), "call", "calls")})", :quiet) << '\n'
        columns = Columns.new(
          gaps.max_of(&.calls.to_s.size),
          gaps.max_of { |gap| location(gap).size },
        )
        if section.by_owner?
          Order.by_owner(gaps).each do |owner, members|
            @io << "  " << paint(Order.owner_name(owner), :heading) << '\n'
            members.each { |gap| row(section, gap, 4, columns) }
          end
        else
          Order.sorted(gaps).each { |gap| row(section, gap, 2, columns) }
        end
        @io.puts
      end

      def summary(fixes : Array(Gap), calls : Int32) : Nil
        outstanding = fixes.reject { |gap| baselined?(gap) }
        text =
          if outstanding.empty?
            "Nothing to fix in #{Counted.of(calls, "call", "calls")}"
          else
            "#{Counted.of(outstanding.size, "fix", "fixes")} to make, covering " \
            "#{outstanding.sum(&.calls)} of #{Counted.of(calls, "call", "calls")}"
          end
        held = fixes.size - outstanding.size
        text += ", #{held} baselined" unless held.zero?
        @io << paint(text, :heading) << '\n'
      end

      def stale(keys : Array(Key)) : Nil
        return if keys.empty?

        text =
          if keys.size == 1
            "1 baselined row is fixed, run --update-baseline to drop it"
          else
            "#{keys.size} baselined rows are fixed, run --update-baseline to drop them"
          end
        @io << paint(text, :quiet) << '\n'
      end

      def skipped(file : Disk::Unreadable) : Nil
        @io << paint("skipped #{@roots.shown(file.path)}: #{file.reason}", :quiet) << '\n'
      end

      private def row(section : Section, gap : Gap, indent : Int32, columns : Columns) : Nil
        held = section.fixable? && baselined?(gap)
        located = location(gap)
        count = gap.calls.to_s.rjust(columns.count)
        @io << " " * indent << paint(count, held ? Role::Quiet : Role::Count)
        @io << "  " << paint(located, held ? Role::Quiet : Role::Location)
        @io << " " * (columns.location - located.size + 2)
        if held
          @io << paint("#{gap.label}  baselined", :quiet) << '\n'
        else
          @io << gap.label << '\n'
        end
        return if @detail.summary?

        margin = " " * (indent + columns.count + 2)
        gap.ordered_sites.each do |site|
          located = "#{@roots.shown(site.path)}:#{site.line}:#{site.column}"
          @io << margin << paint(located, :quiet) << '\n'
        end
      end

      private def baselined?(gap : Gap) : Bool
        @baseline.includes?(gap.key(@roots))
      end

      private def location(gap : Gap) : String
        place = gap.place
        "#{@roots.shown(place.path)}:#{place.line}"
      end

      private def paint(text : String, role : Role) : Colorize::Object(String)
        @styling.paint(text, role)
      end
    end
  end
end
