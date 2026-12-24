require "compiler/crystal/syntax"
require "../syntax"

module Heucristic
  module Syntax
    module WrittenName
      extend self

      def local?(name : String) : Bool
        assigned = Syntax.parse("#{name} = 1", "")
        return false unless assigned.is_a?(Crystal::Assign)

        target = assigned.target
        target.is_a?(Crystal::Var) && target.name == name
      end

      def callable?(name : String) : Bool
        called = Syntax.parse(name.rchop('='), "")
        called.is_a?(Crystal::Call) && called.obj.nil? && called.name == name.rchop('=')
      end
    end
  end
end
