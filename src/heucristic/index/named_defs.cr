require "./def"
require "./owner"

module Heucristic
  module Index
    class NamedDefs
      SCAN_LIMIT = 8

      getter all : Array(Def)

      @by_owner : Hash(Owner, Array(Def))?

      def initialize : Nil
        @all = Array(Def).new
        @by_owner = nil
      end

      def add(entry : Def) : Nil
        @all << entry
        @by_owner = nil
      end

      def drop(path : String) : Nil
        @all.reject!(&.path.==(path))
        @by_owner = nil
      end

      def empty? : Bool
        @all.empty?
      end

      def each_of(owner : Owner, & : Def ->) : Nil
        if @all.size <= SCAN_LIMIT
          @all.each { |entry| yield entry if entry.owner == owner }
        else
          grouped[owner]?.try(&.each { |entry| yield entry })
        end
      end

      def any_of?(owner : Owner) : Bool
        each_of(owner) { return true }
        false
      end

      private def grouped : Hash(Owner, Array(Def))
        @by_owner ||= @all.group_by(&.owner)
      end
    end
  end
end
