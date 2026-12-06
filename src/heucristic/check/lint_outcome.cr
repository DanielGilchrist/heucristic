require "./lint_issue"

module Heucristic
  module Check
    record LintFindings, issues : Array(LintIssue)
    record LintFailed, reason : String

    alias LintOutcome = LintFindings | LintFailed
  end
end
