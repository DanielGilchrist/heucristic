require "compiler/crystal/syntax"

module Heucristic
  module Syntax
    enum FragmentPlace
      Method
      Body

      def self.of(definition : Crystal::Def?) : FragmentPlace
        definition ? Method : Body
      end
    end
  end
end
