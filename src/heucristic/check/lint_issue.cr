require "./lint_severity"

module Heucristic
  module Check
    record LintIssue,
      rule : String,
      severity : LintSeverity,
      message : String,
      line : Int32,
      column : Int32,
      end_line : Int32?,
      end_column : Int32?
  end
end
