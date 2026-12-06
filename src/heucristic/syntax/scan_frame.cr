require "./scan_scope"

module Heucristic
  module Syntax
    record ScanFrame, scope : ScanScope, line : Int32, depth : Int32
  end
end
