require "./linter_auto"
require "./linter_configured"
require "./linter_disabled"

module Heucristic
  module Server
    alias LinterSetting = LinterAuto | LinterDisabled | LinterConfigured
  end
end
