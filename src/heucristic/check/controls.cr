require "compiler/crystal/syntax"
require "../index/sites"
require "../index/workspace"
require "./environment"
require "./inspection"
require "./finding"
require "./macro_arguments"

module Heucristic
  module Check
    struct Controls
      include Inspection

      @workspace : Index::Workspace
      @settled : Settled

      def initialize(environment : Environment) : Nil
        @workspace = environment.workspace
        @settled = environment.settled
      end

      def run(sites : Index::Sites, findings : Array(Finding)) : Nil
        sites.controls.each { |site| check(site, sites.text, findings) }
      end

      private def check(
        site : Syntax::Uses::ControlSite,
        text : Document::Text,
        findings : Array(Finding),
      ) : Nil
        node = site.node
        inside_def = site.context.method_body?
        looped = looped?(site.context.ancestors)
        message = case site.kind
                  in .yield?  then inside_def ? nil : "can't use `yield` outside a method"
                  in .return? then inside_def ? nil : "can't return from top level"
                  in .break?  then looped ? nil : "invalid break"
                  in .next?   then looped ? nil : "invalid next"
                  end
        return unless message
        return if site.context.ancestors.any?(Crystal::ProcLiteral)
        return if MacroArguments.within?(site.context.ancestors, @workspace)
        return if !@settled.expanded? && unexpanded_macro?(site.context.ancestors)
        location = node.location
        return unless location

        span = text.span_at(location, site.kind.keyword.size)
        return unless span

        findings << Finding.new(:misplaced_control, message, span)
      end

      private def unexpanded_macro?(ancestors : Array(Crystal::ASTNode)) : Bool
        ancestors.any? do |node|
          next false unless node.is_a?(Crystal::Call)

          receiver = node.obj
          receiver.nil? || receiver.is_a?(Crystal::Path)
        end
      end

      private def looped?(ancestors : Array(Crystal::ASTNode)) : Bool
        boundary = ancestors.rindex(&.is_a?(Crystal::Def)) || -1
        ancestors[(boundary + 1)..].any? do |node|
          node.is_a?(Crystal::While) || node.is_a?(Crystal::Until) || node.is_a?(Crystal::Block)
        end
      end
    end
  end
end
