require "./comparison"

module Score
  module Types
    class Tally
      enum Wider
        Shown
        Counted
      end

      record Unverified, reason : String

      alias Outcome = Comparison::Verdict | Unverified

      getter wrong : Int32 = 0

      def initialize(@label : String, @wider : Wider) : Nil
        @verdicts = Hash(Comparison::Verdict, Int32).new(0)
        @unverified = Hash(String, Int32).new(0)
      end

      def add(where : String, ours : String, theirs : String, outcome : Outcome) : Nil
        case outcome
        in Unverified then @unverified[outcome.reason] += 1
        in Comparison::Verdict
          @verdicts[outcome] += 1
          @wrong += 1 if outcome.wrong?
          puts "  #{marker(outcome)} #{where}: #{ours}, compiler: #{theirs}" if listed?(outcome)
        end
      end

      def print : Nil
        counts = Comparison::Verdict.values.map do |verdict|
          "#{verdict.to_s.downcase}: #{@verdicts[verdict]}"
        end
        puts "#{@label} #{counts.join(", ")}, unverified: #{@unverified.values.sum}"
        @unverified.to_a.sort_by { |reason, count| {-count, reason} }.each do |reason, count|
          puts "  ? #{count}x #{reason}"
        end
      end

      private def listed?(verdict : Comparison::Verdict) : Bool
        case verdict
        in .wrong?          then true
        in .wider?          then @wider.shown?
        in .same?, .merged? then false
        end
      end

      private def marker(verdict : Comparison::Verdict) : String
        case verdict
        in .same?   then "="
        in .wider?  then "+"
        in .merged? then "~"
        in .wrong?  then "X"
        end
      end
    end
  end
end
