require "compiler/crystal/syntax"
require "./flow"

module Heucristic
  module Resolve
    struct CaseTests
      record Whole
      record Element, index : Int32
      record Untested

      alias Subject = Whole | Element | Untested
      alias Test = Flow::IsA | Flow::RespondsTo

      def self.of(subject : Crystal::ASTNode?, name : String) : CaseTests
        new(subject_of(subject, name))
      end

      private def self.subject_of(subject : Crystal::ASTNode?, name : String) : Subject
        subject = subject.target if subject.is_a?(Crystal::Assign)
        if subject.is_a?(Crystal::TupleLiteral)
          index = subject.elements.index { |element| variable?(element, name) }
          return index ? Element.new(index) : Untested.new
        end

        variable?(subject, name) ? Whole.new : Untested.new
      end

      private def self.variable?(node : Crystal::ASTNode?, name : String) : Bool
        node.is_a?(Crystal::Var) && node.name == name
      end

      def initialize(@subject : Subject) : Nil
      end

      def tested? : Bool
        !@subject.is_a?(Untested)
      end

      def taken(conds : Array(Crystal::ASTNode)) : Array(Test)
        subject = @subject
        case subject
        in Whole
          only = conds.size == 1 ? conds[0] : nil
          (responds = responding(only, true)) ? [responds] of Test : any_type(conds)
        in Element
          elements = conds.compact_map { |cond| element_at(cond, subject.index) }
          elements.size == conds.size ? any_type(elements) : Array(Test).new
        in Untested then Array(Test).new
        end
      end

      def passed(conds : Array(Crystal::ASTNode)) : Array(Test)
        tests = Array(Test).new
        return tests unless @subject.is_a?(Whole)

        conds.each do |cond|
          if (type = Flow.tested_type(cond))
            tests << Flow::IsA.new([type], false)
          elsif (responds = responding(cond, false))
            tests << responds
          end
        end
        tests
      end

      private def any_type(conds : Array(Crystal::ASTNode)) : Array(Test)
        types = conds.compact_map { |cond| Flow.tested_type(cond) }
        types.size == conds.size ? [Flow::IsA.new(types, true)] of Test : Array(Test).new
      end

      private def element_at(cond : Crystal::ASTNode, index : Int32) : Crystal::ASTNode?
        cond.elements[index]? if cond.is_a?(Crystal::TupleLiteral)
      end

      private def responding(cond : Crystal::ASTNode?, positive : Bool) : Flow::RespondsTo?
        return unless cond.is_a?(Crystal::RespondsTo) && cond.obj.is_a?(Crystal::ImplicitObj)

        Flow::RespondsTo.new(cond.name, positive)
      end
    end
  end
end
