require "compiler/crystal/syntax"
require "./broken"

module Heucristic
  module Syntax
    record Recovered, tree : Crystal::ASTNode, error : Broken, repairs : Array(String)
  end
end
