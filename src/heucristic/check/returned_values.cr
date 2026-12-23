require "compiler/crystal/syntax"
require "../index/sites"
require "../resolve/receiver"

module Heucristic
  module Check
    struct ReturnedValues
      record Returned, node : Crystal::ASTNode?, type : Resolve::Resolution

      def initialize(@receiver : Resolve::Receiver) : Nil
      end

      def of(site : Syntax::Uses::DefSite, sites : Index::Sites) : Array(Returned)
        node = site.node
        values = Array(Returned).new
        body = node.body
        leaves(body, site.context.inside(node, body), values)
        sites.controls.each do |control|
          next unless control.kind.return? && control.context.def_node.try(&.same?(node))
          next if control.context.ancestors.any?(Crystal::ProcLiteral)

          exp = control.node.as?(Crystal::Return).try(&.exp)
          if exp
            values << Returned.new(exp, @receiver.typed(exp, control.context.inside(exp)))
          else
            values << Returned.new(control.node, Resolve::TypeRef.of(:nil))
          end
        end
        values
      end

      private def leaves(
        node : Crystal::ASTNode,
        context : Syntax::Context,
        values : Array(Returned),
      ) : Nil
        case node
        in Crystal::Nop then values << Returned.new(nil, Resolve::TypeRef.of(:nil))
        in Crystal::Expressions
          last = node.expressions.last?
          return values << Returned.new(nil, Resolve::TypeRef.of(:nil)) unless last

          leaves(last, context.inside(last), values)
        in Crystal::ExceptionHandler
          otherwise = node.else
          leaves(otherwise || node.body, context.inside(otherwise || node.body), values)
          node.rescues.try &.each do |handler|
            leaves(handler.body, context.inside(handler, handler.body), values)
          end
        in Crystal::If, Crystal::Unless
          leaves(node.then, context.inside(node.then), values)
          leaves(node.else, context.inside(node.else), values)
        in Crystal::Case
          node.whens.each do |branch|
            leaves(branch.body, context.inside(branch, branch.body), values)
          end
          otherwise = node.else
          leaves(otherwise, context.inside(otherwise), values) if otherwise
          return if otherwise || node.exhaustive?

          values << Returned.new(node, Resolve::TypeRef.of(:nil))
        in Crystal::ASTNode
          values << Returned.new(node, @receiver.typed(node, context))
        end
      end
    end
  end
end
