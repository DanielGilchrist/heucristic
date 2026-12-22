require "../corpus"
require "../outcome"
require "./comparison"
require "./compiled_type"
require "./compiler"
require "./tally"

module Score
  module Types
    class Audit
      record Site, path : String, line : Int32, column : Int32, name : String

      def initialize(@corpus : Corpus, @main : String, @defines : Array(String)) : Nil
        @compiled = CompiledType.new(@corpus.types)
        @comparison = Comparison.new(@corpus.types)
      end

      def run(outcomes : Array(Outcome)) : Int32
        puts
        puts "comparing every type with the compiler's"
        output = Compiler.output(@corpus.root, @main, @defines)
        if output.is_a?(Compiler::Failed)
          STDERR.puts output.reason
          return 1
        end

        wrong = instance_vars(output.instance_vars) + calls(output.calls, outcomes)
        wrong.zero? ? 0 : 2
      end

      private def instance_vars(variables : Array(CompilerTypes::InstanceVar)) : Int32
        tally = Tally.new("instance variables", wider: :shown)
        variables.each do |variable|
          owner = Heucristic::Index::Public.new(variable.owner.partition('(')[0])
          next if @corpus.workspace.namespaces(owner).empty?

          type_vars = @corpus.types.type_vars_of(owner)
          enclosing = [owner] of Heucristic::Index::Identity
          context = Heucristic::Syntax::Context.new(enclosing, type_vars, nil)
          ours = @corpus.receiver.instance_var(variable.name, context)
          outcome = compare(ours, [variable.type], type_vars)
          tally.add("#{variable.owner}#{variable.name}", ours.to_s, variable.type, outcome)
        end
        tally.print
        tally.wrong
      end

      private def calls(compiled : Array(CompilerTypes::Call), outcomes : Array(Outcome)) : Int32
        types = compiled.to_h do |call|
          {Site.new(call.path, call.line, call.column, call.name), call.types}
        end
        tally = Tally.new("calls", wider: :counted)
        outcomes.each do |outcome|
          site = Site.new(outcome.path, outcome.line, outcome.column, outcome.name)
          theirs = types[site]? || Array(String).new
          compared = compare(outcome.result, theirs, Array(String).new)
          where = "#{@corpus.relative(outcome.location)} #{outcome.name}"
          tally.add(where, outcome.result.to_s, theirs.join(" | "), compared)
        end
        tally.print
        tally.wrong
      end

      private def compare(
        ours : Heucristic::Resolve::Resolution,
        theirs : Array(String),
        type_vars : Array(String),
      ) : Tally::Outcome
        if ours.is_a?(Heucristic::Resolve::Unknown)
          return Tally::Unverified.new("heucristic does not type it")
        end
        unless @comparison.complete?(ours)
          return Tally::Unverified.new("heucristic only types part of it")
        end
        return Tally::Unverified.new("the compiler never types it") if theirs.empty?

        members = Array(Heucristic::Resolve::Resolution).new(theirs.size)
        theirs.each do |text|
          read = @compiled.read(text, type_vars)
          return Tally::Unverified.new("a type heucristic cannot read") if read.is_a?(Unreadable)

          members.concat(Heucristic::Resolve::UnionRef.members_of(read))
        end
        @comparison.verdict(ours, Heucristic::Resolve::UnionRef.join(members))
      end
    end
  end
end
