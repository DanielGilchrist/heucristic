require "json"
require "./lint_issue"
require "./lint_outcome"
require "./lint_severity"

module Heucristic
  module Check
    module LintParser
      extend self

      def parse(raw : String) : LintOutcome
        report = JSON.parse(raw)
        sources = array_at(report, "sources")
        raws = sources.flat_map { |source| array_at(source, "issues") }
        issues = raws.compact_map { |raw_issue| issue_of(raw_issue) }
        unless issues.size == raws.size
          return LintFailed.new("ameba reported an issue without a usable location or severity")
        end

        LintFindings.new(issues)
      rescue error : JSON::ParseException
        LintFailed.new("ameba's output is not JSON: #{error.message}")
      end

      private def array_at(value : JSON::Any, key : String) : Array(JSON::Any)
        value[key]?.try(&.as_a?) || Array(JSON::Any).new
      end

      private def issue_of(issue : JSON::Any) : LintIssue?
        severity = LintSeverity.from_ameba(issue["severity"]?.try(&.as_s?))
        rule = issue["rule_name"]?.try(&.as_s?)
        message = issue["message"]?.try(&.as_s?)
        location = issue["location"]?
        return unless severity && rule && message && location

        line = location["line"]?.try(&.as_i?)
        column = location["column"]?.try(&.as_i?)
        return unless line && column

        ending = issue["end_location"]?
        LintIssue.new(
          rule: rule,
          severity: severity,
          message: message,
          line: line,
          column: column,
          end_line: ending.try { |found| found["line"]?.try(&.as_i?) },
          end_column: ending.try { |found| found["column"]?.try(&.as_i?) },
        )
      end
    end
  end
end
