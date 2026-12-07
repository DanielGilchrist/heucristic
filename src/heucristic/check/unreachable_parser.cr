require "./unreachable_finding"
require "./unreachable_outcome"

module Heucristic
  module Check
    module UnreachableParser
      extend self

      def parse(raw : String) : UnreachableOutcome
        findings = Array(UnreachableFinding).new
        raw.lines.reject(&.empty?).each do |line|
          found = finding_of(line)
          return UnreachableFailed.new("unexpected output: #{line}") unless found

          findings << found
        end
        UnreachableFindings.new(findings)
      end

      private def finding_of(line : String) : UnreachableFinding?
        fields = line.split('\t')
        return unless fields.size == 3

        location = fields[0].split(':')
        return unless location.size == 3

        path = location[0]
        line_number = location[1].to_i?
        column = location[2].to_i?
        lines = fields[2].split(' ', 2)[0]?.try(&.to_i?)
        return unless line_number && column && lines

        UnreachableFinding.new(path, line_number, column, fields[1], lines)
      end
    end
  end
end
