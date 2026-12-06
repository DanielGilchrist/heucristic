require "./broken"
require "./recovered"
require "./recovery"

module Heucristic
  module Syntax
    class RecoverySearch
      MAX_DEPTH    = 16
      MAX_ATTEMPTS = 48

      def initialize(@path : String, @error : Broken) : Nil
        @attempts = 0
      end

      def run(source : String) : Recovered?
        walk(source, Array(String).new)
      end

      private def walk(source : String, repairs : Array(String)) : Recovered?
        return if @attempts >= MAX_ATTEMPTS || repairs.size >= MAX_DEPTH

        @attempts += 1
        parsed = Syntax.parse(source, @path)
        return Recovered.new(parsed, @error, repairs) if parsed.is_a?(Crystal::ASTNode)

        Recovery.candidates(parsed, source).each do |repair|
          found = walk(Recovery.apply(source, repair), repairs + [repair.description])
          return found if found
        end
        nil
      end
    end
  end
end
