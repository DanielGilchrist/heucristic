require "./baseline"
require "./counted"
require "./escape"
require "./format"
require "./gap"
require "./order"
require "./outside"
require "./place"
require "./roots"
require "./section"

module Heucristic
  module Untyped
    class Annotations
      def initialize(@io : IO, @roots : Roots, @baseline : Baseline) : Nil
      end

      def section(section : Section, gaps : Array(Gap), format : Format) : Nil
        return unless section.fixable?

        Order.rows(section, gaps).each do |gap|
          next if @baseline.includes?(gap.key(@roots))

          case format
          in .quickfix? then quickfix(section, gap)
          in .github?   then github(section, gap)
          end
        end
      end

      private def quickfix(section : Section, gap : Gap) : Nil
        place = gap.place
        @io << @roots.openable(place.path) << ':' << place.line << ':' << place.column << ": "
        @io << problem(section, gap) << " (" << calls(gap) << ")\n"
      end

      private def github(section : Section, gap : Gap) : Nil
        @io << "::error" << location(section, gap) << "::"
        text = "#{problem(section, gap)} (#{calls(gap)}#{defined_at(section, gap)})"
        @io << Escape.message(text) << '\n'
      end

      private def location(section : Section, gap : Gap) : String
        place = github_place(section, gap)
        return "" unless place

        case (path = @roots.in_project(place.path))
        in String  then " file=#{Escape.field(path)},line=#{place.line},col=#{place.column}"
        in Outside then ""
        end
      end

      private def github_place(section : Section, gap : Gap) : Place?
        case section
        in .return_type?, .declaration?, .foreign? then gap.place
        in .shim?
          site = gap.ordered_sites.find { |candidate| @roots.holds?(candidate.path) }
          Place.new(site.path, site.line, site.column) if site
        end
      end

      private def defined_at(section : Section, gap : Gap) : String
        return "" unless section.shim?

        place = gap.place
        "; defined at #{@roots.shown(place.path)}:#{place.line}"
      end

      private def problem(section : Section, gap : Gap) : String
        case (fix = gap.fix)
        in Resolve::Unknown::MissingReturn
          suffix = section.shim? ? ": add a shim in shims/" : ""
          "#{fix.definition.qualified} has no return type#{suffix}"
        in Resolve::Unknown::UndeclaredInstanceVar
          "#{fix.variable.name} in #{fix.variable.owner.name} needs a declared type"
        end
      end

      private def calls(gap : Gap) : String
        Counted.of(gap.calls, "call", "calls")
      end
    end
  end
end
