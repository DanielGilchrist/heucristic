require "compiler/crystal/syntax"
require "./access"

module Heucristic
  module Syntax
    record VariableUse, location : Crystal::Location, access : Access
  end
end
