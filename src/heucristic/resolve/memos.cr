require "compiler/crystal/syntax"
require "./body_facts"
require "./closures"
require "./resolution"
require "../syntax/broken"

module Heucristic
  module Resolve
    class Memos
      KEPT_FILES = 4

      class Group
        getter facts : Hash(UInt64, BodyFacts)
        getter closures : Hash(UInt64, Closures)
        getter typed_values : Hash(UInt64, Receiver::TypedValue)
        getter loops : Hash(Receiver::LoopKey, Receiver::TypedValue)
        getter call_results : Hash(Receiver::CallKey, Receiver::CachedCall)
        getter constructions : Hash(Receiver::ConstructionKey, Receiver::CachedCall)
        getter block_inputs : Hash({UInt64, Int32}, Resolution)
        getter yield_scopes : Hash(UInt64, Resolution | Receiver::Unscoped)
        getter expanded : Hash(UInt64, MacroExpansions::Expanded | Syntax::Broken)
        getter macro_assigned : Hash(UInt64, Hash(String, String))

        def initialize : Nil
          @exit_answers = Hash(String, Hash(UInt64, Bool)).new
          @facts = Hash(UInt64, BodyFacts).new
          @closures = Hash(UInt64, Closures).new
          @typed_values = Hash(UInt64, Receiver::TypedValue).new
          @loops = Hash(Receiver::LoopKey, Receiver::TypedValue).new
          @call_results = Hash(Receiver::CallKey, Receiver::CachedCall).new
          @constructions = Hash(Receiver::ConstructionKey, Receiver::CachedCall).new
          @block_inputs = Hash({UInt64, Int32}, Resolution).new
          @yield_scopes = Hash(UInt64, Resolution | Receiver::Unscoped).new
          @expanded = Hash(UInt64, MacroExpansions::Expanded | Syntax::Broken).new
          @macro_assigned = Hash(UInt64, Hash(String, String)).new
        end

        def exit_answers(filename : String) : Hash(UInt64, Bool)
          @exit_answers[filename] ||= Hash(UInt64, Bool).new
        end

        def forget(path : String) : Nil
          @exit_answers.delete(path)
          @facts.clear
          @closures.clear
          @typed_values.clear
          @loops.clear
          @call_results.clear
          @constructions.clear
          @block_inputs.clear
          @yield_scopes.clear
          @expanded.clear
          @macro_assigned.clear
        end
      end

      @focus : String?
      @current : Group

      delegate facts, closures, typed_values, loops, call_results, constructions,
        block_inputs, yield_scopes, expanded, macro_assigned, exit_answers, to: @current

      def initialize : Nil
        @groups = Hash(String?, Group).new
        @focus = nil
        @current = Group.new
        @groups[@focus] = @current
      end

      def focus(path : String?) : Nil
        return if path == @focus

        @focus = path
        @current = @groups.delete(path) || Group.new
        @groups[path] = @current
        while @groups.size > KEPT_FILES
          @groups.shift
        end
      end

      def clear : Nil
        @groups.clear
        @current = Group.new
        @groups[@focus] = @current
      end

      def forget(path : String) : Nil
        @groups.each_value(&.forget(path))
      end
    end
  end
end
