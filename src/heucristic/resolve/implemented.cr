require "../index/def"

module Heucristic
  module Resolve
    module Implemented
      extend self

      def by_any?(declared : Index::Def, reached : Array(Index::Def)) : Bool
        return false unless declared.abstract_def

        reached.any? { |entry| !entry.abstract_def && entry.owner != declared.owner }
      end
    end
  end
end
