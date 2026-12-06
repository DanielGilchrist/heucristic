module Heucristic
  module Server
    record FormatFormatted, text : String
    record FormatUnchanged
    record FormatFailed, reason : String
    record FormatMissing

    alias FormatResult = FormatFormatted | FormatUnchanged | FormatFailed
  end
end
