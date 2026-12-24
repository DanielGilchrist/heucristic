require "../index/identity"
require "./resolution"
require "./scope"
require "./visit"

module Heucristic
  module Resolve
    class OpenVariables
      LIMIT = 256

      record Key, visit : InstanceVarVisit, scope : Scope

      def initialize : Nil
        @settled = Hash(Key, Resolution).new
        @open = 0
        @opened = 0
        @lowest_cut = Int32::MAX
      end

      def self.kept(visiting : Array(Visit)) : Array(Visit)
        visiting.select { |visit| visit.is_a?(InstanceVarVisit) || visit.is_a?(IncluderVisit) }
      end

      def cut?(visit : InstanceVarVisit | IncluderVisit, visiting : Array(Visit)) : Bool
        index = visiting.index(visit)
        return false unless index

        @lowest_cut = Math.min(@lowest_cut, index)
        true
      end

      def type(key : Key, visiting : Array(Visit), & : Array(Visit) -> Resolution) : Resolution
        settled = @settled[key]?
        return settled if settled
        return key.visit.cycle if cut?(key.visit, visiting)
        return exhausted(key) if @opened >= LIMIT

        outer = @lowest_cut
        @lowest_cut = Int32::MAX
        @open += 1
        @opened += 1
        found = yield visiting + [key.visit]
        @open -= 1
        complete = @lowest_cut >= visiting.size
        @lowest_cut = complete ? outer : Math.min(outer, @lowest_cut)
        @open == 0 ? release : (@settled[key] = found if complete)
        found
      end

      private def exhausted(key : Key) : Unknown
        Unknown.new(
          :too_deep, "#{key.visit.name} depends on more than #{LIMIT} other instance variables"
        )
      end

      private def release : Nil
        @settled.clear
        @opened = 0
        @lowest_cut = Int32::MAX
      end
    end
  end
end
