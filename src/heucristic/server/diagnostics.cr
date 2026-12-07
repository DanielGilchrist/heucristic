require "lsprotocol"
require "../syntax/broken"
require "../document/text"
require "../check/compiler_error"
require "../check/finding"
require "../check/lint_issue"
require "../check/unreachable_finding"
require "../check/lint_severity"

module Heucristic
  module Server
    module Diagnostics
      extend self

      SOURCE   = "heucristic"
      COMPILER = "crystal"
      LINTER   = "ameba"

      def for(broken : Syntax::Broken, text : Document::Text) : Array(LSProtocol::Diagnostic)
        stop = broken.at.advance(broken.size || 1)
        span = text.span(broken.at, stop)
        range = span.is_a?(Document::Span) ? span.to_range : last_resort_range(broken.at.line)

        [LSProtocol::Diagnostic.new(
          message: broken.message,
          range: range,
          severity: LSProtocol::DiagnosticSeverity::Error,
          source: SOURCE,
        )]
      end

      def compiler(
        frame : Check::CompilerError,
        trace : Array(Check::CompilerError),
        text : Document::Text?,
      ) : LSProtocol::Diagnostic
        LSProtocol::Diagnostic.new(
          message: compiler_message(trace),
          range: compiler_range(frame, text),
          severity: LSProtocol::DiagnosticSeverity::Error,
          source: COMPILER,
        )
      end

      def lint(issue : Check::LintIssue, text : Document::Text) : LSProtocol::Diagnostic
        LSProtocol::Diagnostic.new(
          message: issue.message,
          range: lint_range(issue, text),
          severity: lint_severity(issue.severity),
          source: LINTER,
          code: issue.rule,
        )
      end

      def unreachable(finding : Check::UnreachableFinding) : LSProtocol::Diagnostic
        start = LSProtocol::Position.new(
          line: (finding.line - 1).to_u32, character: (finding.column - 1).to_u32
        )
        method = finding.name.split(/[#.]/).last
        stop = LSProtocol::Position.new(
          line: start.line, character: start.character + "def #{method}".size.to_u32
        )
        LSProtocol::Diagnostic.new(
          message: "#{finding.name} is never called (#{finding.lines} lines)",
          range: LSProtocol::Range.new(start: start, end: stop),
          severity: LSProtocol::DiagnosticSeverity::Hint,
          source: COMPILER,
          code: "unreachable",
          tags: [LSProtocol::DiagnosticTag::Unnecessary],
        )
      end

      def warning(finding : Check::Finding) : LSProtocol::Diagnostic
        LSProtocol::Diagnostic.new(
          message: finding.message,
          range: finding.span.to_range,
          severity: LSProtocol::DiagnosticSeverity::Warning,
          source: SOURCE,
          code: finding.rule.code,
        )
      end

      def none : Array(LSProtocol::Diagnostic)
        Array(LSProtocol::Diagnostic).new
      end

      private def lint_severity(severity : Check::LintSeverity) : LSProtocol::DiagnosticSeverity
        case severity
        in .error?       then LSProtocol::DiagnosticSeverity::Error
        in .warning?     then LSProtocol::DiagnosticSeverity::Warning
        in .information? then LSProtocol::DiagnosticSeverity::Information
        end
      end

      private def lint_range(issue : Check::LintIssue, text : Document::Text) : LSProtocol::Range
        start = Document::Point.new(issue.line, issue.column)
        end_line = issue.end_line
        end_column = issue.end_column
        stop = end_line && end_column ? Document::Point.new(end_line, end_column) : start
        span = text.span(start, stop)
        span.is_a?(Document::Span) ? span.to_range : last_resort_range(issue.line)
      end

      private def compiler_message(trace : Array(Check::CompilerError)) : String
        trace.map { |error| compiler_line(error) }.join("\n")
      end

      private def compiler_line(error : Check::CompilerError) : String
        "#{File.basename(error.file)}:#{error.line}:#{error.column}: #{error.message}"
      end

      private def compiler_range(
        error : Check::CompilerError,
        text : Document::Text?,
      ) : LSProtocol::Range
        line = error.line || 1
        start = Document::Point.new(line, error.column)
        return last_resort_range(line) unless text

        size = error.size.zero? ? identifier_size(text, start) : error.size
        span = text.span(start, start.advance(Math.max(size, 1)))
        span.is_a?(Document::Span) ? span.to_range : last_resort_range(line)
      end

      private def identifier_size(text : Document::Text, start : Document::Point) : Int32
        position = text.position(start)
        return 1 if position.is_a?(Document::OutOfRange)

        offset = text.offset(position)
        return 1 if offset.is_a?(Document::OutOfRange)

        rest = text.source.byte_slice(offset, text.source.bytesize - offset)
        rest.each_char.take_while { |char| identifier?(char) }.size
      end

      private def identifier?(char : Char) : Bool
        char.alphanumeric? || char == '_' || char == '?' || char == '!'
      end

      private def last_resort_range(line : Int32) : LSProtocol::Range
        zero_based = Math.max(line - 1, 0).to_u32
        Document::Span.new(zero_based, 0_u32, zero_based, 0_u32).to_range
      end
    end
  end
end
