require "compiler/crystal/syntax"

module Heucristic
  module Index
    record AtTypeLevel
    record InInitialize
    record InMethod
    record ReadsMethod, signature : Crystal::Def

    alias AssignedIn = AtTypeLevel | InInitialize | InMethod | ReadsMethod
  end
end
