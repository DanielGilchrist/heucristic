require "compiler/crystal/syntax"
require "./fragment_place"

module Heucristic
  module Syntax
    class FragmentParser < Crystal::Parser
      def initialize(source : String, variables : Set(String), place : FragmentPlace) : Nil
        super(source, nil, [variables])
        @def_nest = 1 if place.method?
      end
    end
  end
end
