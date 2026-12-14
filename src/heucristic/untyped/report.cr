require "../disk"
require "./annotations"
require "./baseline"
require "./gap"
require "./key"
require "./output"
require "./printer"
require "./roots"
require "./section"

module Heucristic
  module Untyped
    class Report
      getter gaps : Array(Gap)

      def initialize(
        root : String,
        libraries : Array(String),
        @calls : Int32,
        @gaps : Array(Gap),
        @unreadable : Array(Disk::Unreadable),
      ) : Nil
        @roots = Roots.new(root, libraries)
      end

      def outstanding?(baseline : Baseline) : Bool
        keys.any? { |key| !baseline.includes?(key) }
      end

      def keys : Array(Key)
        fixes.map(&.key(@roots))
      end

      def render(io : IO, output : Output, baseline : Baseline) : Nil
        case output
        in Human  then human(io, output, baseline)
        in Format then machine(io, output, baseline)
        end
      end

      private def human(io : IO, output : Human, baseline : Baseline) : Nil
        printer = Printer.new(io, output.detail, output.styling, @roots, baseline)
        sections.each { |section, gaps| printer.section(section, gaps) }
        printer.summary(fixes, @calls)
        printer.stale(baseline.stale(keys))
        @unreadable.each { |file| printer.skipped(file) }
      end

      private def machine(io : IO, format : Format, baseline : Baseline) : Nil
        annotations = Annotations.new(io, @roots, baseline)
        sections.each { |section, gaps| annotations.section(section, gaps, format) }
      end

      private def sections : Array({Section, Array(Gap)})
        by_section = @gaps.group_by(&.section(@roots))
        Section.values.compact_map do |section|
          gaps = by_section[section]?
          {section, gaps} if gaps
        end
      end

      private def fixes : Array(Gap)
        @gaps.select(&.section(@roots).fixable?)
      end
    end
  end
end
