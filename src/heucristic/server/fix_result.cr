module Heucristic
  module Server
    record FixApplied, text : String
    record FixUnchanged
    record FixFailed, reason : String
    record FixMissing

    alias FixResult = FixApplied | FixUnchanged | FixFailed
  end
end
