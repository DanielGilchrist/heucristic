require "./unreachable_finding"

module Heucristic
  module Check
    record UnreachableFindings, findings : Array(UnreachableFinding)
    record UnreachableFailed, reason : String

    alias UnreachableOutcome = UnreachableFindings | UnreachableFailed
  end
end
