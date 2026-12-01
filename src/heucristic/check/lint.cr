require "json"

module Heucristic
  module Check
    module Lint
      enum Severity
        Error
        Warning
        Information
      end

      record Issue,
        rule : String,
        severity : Severity,
        message : String,
        line : Int32,
        column : Int32,
        end_line : Int32?,
        end_column : Int32? do
        def self.parse(raw : Raw) : Issue?
          severity = Raw.severity_of(raw.severity)
          start = raw.location
          return unless severity
          return unless (line = start.line) && (column = start.column)

          stop = raw.end_location
          new(
            rule: raw.rule_name,
            severity: severity,
            message: raw.message,
            line: line,
            column: column,
            end_line: stop.line,
            end_column: stop.column,
          )
        end
      end

      record Findings, issues : Array(Issue)
      record Failed, reason : String

      alias Outcome = Findings | Failed

      struct Location
        include JSON::Serializable

        getter line : Int32?
        getter column : Int32?
      end

      struct Raw
        include JSON::Serializable

        @[JSON::Field(key: "rule_name")]
        getter rule_name : String

        getter severity : String
        getter message : String
        getter location : Location

        @[JSON::Field(key: "end_location")]
        getter end_location : Location

        def self.severity_of(raw : String) : Severity?
          case raw
          when "Error"      then Severity::Error
          when "Warning"    then Severity::Warning
          when "Convention" then Severity::Information
          end
        end
      end

      struct Source
        include JSON::Serializable

        getter issues : Array(Raw)
      end

      struct Report
        include JSON::Serializable

        getter sources : Array(Source)
      end

      def self.parse(raw : String) : Outcome
        report = Report.from_json(raw)
        raws = report.sources.flat_map(&.issues)
        issues = raws.compact_map { |issue| Issue.parse(issue) }
        unless issues.size == raws.size
          return Failed.new("ameba reported an issue without a usable location or severity")
        end

        Findings.new(issues)
      rescue error : JSON::ParseException
        Failed.new("ameba's output is not JSON: #{error.message}")
      end
    end
  end
end
