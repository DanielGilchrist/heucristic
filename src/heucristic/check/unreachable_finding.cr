module Heucristic
  module Check
    record UnreachableFinding,
      path : String,
      line : Int32,
      column : Int32,
      name : String,
      lines : Int32
  end
end
