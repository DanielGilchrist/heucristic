require "compiler/crystal/syntax"
require "../syntax/well_known"

module Heucristic
  module Index
    module Construction
      record Elsewhere
      record ThroughAny
      record Through, given : Int32, names : Array(String)

      alias Kind = Elsewhere | ThroughAny | Through

      def self.of(node : Crystal::Def, last : Crystal::ASTNode?) : Kind
        return Elsewhere.new unless node.receiver && Syntax::WellKnown::New.named?(node.name)
        return Elsewhere.new unless last.is_a?(Crystal::Call) && last.block.nil?

        obj = last.obj
        on_self = obj.is_a?(Crystal::Var) && Syntax::WellKnown::SelfName.named?(obj.name)
        return Elsewhere.new unless obj.nil? || on_self
        return passed_by(last) if Syntax::WellKnown::New.named?(last.name)

        obj.nil? && Syntax::WellKnown::Super.named?(last.name) ? ThroughAny.new : Elsewhere.new
      end

      private def self.passed_by(call : Crystal::Call) : Kind
        unpacked = call.args.any? do |argument|
          argument.is_a?(Crystal::Splat) || argument.is_a?(Crystal::DoubleSplat)
        end
        return ThroughAny.new if unpacked

        named = call.named_args || Array(Crystal::NamedArgument).new
        Through.new(call.args.size, named.map(&.name))
      end
    end
  end
end
