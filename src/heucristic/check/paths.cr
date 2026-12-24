require "compiler/crystal/syntax"
require "../index/sites"
require "../index/workspace"
require "../resolve/types"
require "../resolve/scope"
require "./environment"
require "./inspection"
require "./finding"
require "./settled"
require "./macro_arguments"

module Heucristic
  module Check
    struct Paths
      include Inspection

      @workspace : Index::Workspace
      @types : Resolve::Types
      @settled : Settled

      def initialize(@environment : Environment) : Nil
        @workspace = @environment.workspace
        @types = @environment.types
        @settled = @environment.settled
      end

      def run(sites : Index::Sites, findings : Array(Finding)) : Nil
        return unless @settled.program?

        sites.paths.each { |site| check(site, sites.text, findings) }
      end

      private def check(
        site : Syntax::Uses::PathSite,
        text : Document::Text,
        findings : Array(Finding),
      ) : Nil
        path = site.path
        location = path.location
        return unless location
        return if MacroArguments.within?(site.context.ancestors, site.context, @environment)
        return if site.context.in_pending?
        return if inside_lib?(site.context) || inside_unused?(site.context)
        return if abstract_parameter?(site.context)

        scope = Resolve::Scope.of(site.context)
        named = Syntax::Named.new(path.names, path.global?)
        located = @types.locate_any(named, scope)
        return unless located.is_a?(Resolve::Unknown) && located.reason.unresolved_name?
        resolved = @types.resolve(named, scope)
        return unless resolved.is_a?(Resolve::Unknown) && resolved.reason.unresolved_name?
        return unless provable?(path, scope)

        span = text.span_at(location, path.to_s.size)
        return unless span

        findings << Finding.new(:undefined_constant, "undefined constant #{path}", span)
      end

      private def provable?(path : Crystal::Path, scope : Resolve::Scope) : Bool
        return false if lib_named?(path.names[0], scope.path) || type_var?(path.names[0], scope)
        return enclosing_settled?(scope) if path.names.size == 1

        head = @types.locate_any(Syntax::Named.new(path.names[0...-1], path.global?), scope)
        return false if head.is_a?(Resolve::Unknown)
        return false if @workspace.lib?(head) || further_out?(path, scope)

        @settled.namespace?(head)
      end

      private def further_out?(path : Crystal::Path, scope : Resolve::Scope) : Bool
        return false if path.global?

        heads = @types.candidates(Syntax::Named.new(path.names[0, 1], false), scope)
        heads.any? do |head|
          names = head.name.split("::") + path.names[1..]
          !@types.locate_any(Syntax::Named.new(names, true), scope).is_a?(Resolve::Unknown)
        end
      end

      private def abstract_parameter?(context : Syntax::Context) : Bool
        definition = context.def_node
        return false unless definition && definition.abstract?

        context.ancestors.any?(Crystal::Arg)
      end

      private def inside_unused?(context : Syntax::Context) : Bool
        context.ancestors.any? do |node|
          next false unless node.is_a?(Crystal::Assign)
          target = node.target
          next false unless target.is_a?(Crystal::Path)

          @workspace.path_uses(target.names.last).all? { |use| declares?(use) }
        end
      end

      private def declares?(use : Index::PathUse) : Bool
        use.context.ancestors.reverse_each.first(2).any? do |node|
          node.is_a?(Crystal::Assign) && node.target.same?(use.path)
        end
      end

      private def type_var?(name : String, scope : Resolve::Scope) : Bool
        scope.chain.any? do |owner|
          owner.is_a?(Index::Identity) && @types.type_vars_of(owner).includes?(name)
        end
      end

      private def lib_named?(name : String, path : String?) : Bool
        return true if @workspace.lib?(Index::Public.new(name))

        !path.nil? && @workspace.lib?(Index::FilePrivate.new(name, path))
      end

      private def enclosing_settled?(scope : Resolve::Scope) : Bool
        scope.chain.all? do |owner|
          owner.is_a?(Index::TopLevel) || @settled.namespace?(owner)
        end
      end

      private def inside_lib?(context : Syntax::Context) : Bool
        context.enclosing.any? do |namespace|
          @workspace.lib?(namespace)
        end
      end
    end
  end
end
