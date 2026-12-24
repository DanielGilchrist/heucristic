require "../index/macro_target"

module Heucristic
  module Resolve
    struct Compiled
      NONE = Compiled.new(Hash(Index::MacroTarget, Set(String)).new, Array(String).new)

      @shim_prefixes : Array(String)

      def initialize(
        @targets : Hash(Index::MacroTarget, Set(String)),
        shim_roots : Array(String),
      ) : Nil
        @shim_prefixes = shim_roots.map { |shim_root| shim_root + "/" }
      end

      def known?(path : String) : Bool
        @targets.each_value { |files| return true if files.includes?(path) }
        false
      end

      def only_loose?(path : String) : Bool
        found = false
        @targets.each do |target, files|
          next unless files.includes?(path)
          return false unless target.loose?

          found = true
        end
        found
      end

      def loaded?(caller_path : String, path : String) : Bool
        return true unless known?(caller_path)
        return true if @shim_prefixes.any? { |prefix| path.starts_with?(prefix) }

        shared?(caller_path, path)
      end

      def shared?(caller_path : String, path : String) : Bool
        return true if Index::MacroTarget.generated?(path)

        @targets.each_value do |files|
          return true if files.includes?(caller_path) && files.includes?(path)
        end
        false
      end
    end
  end
end
