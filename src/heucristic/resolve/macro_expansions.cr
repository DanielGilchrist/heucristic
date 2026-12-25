require "compiler/crystal/syntax"
require "../index/macro_call"
require "../index/workspace"
require "../syntax"
require "../syntax/broken"
require "../syntax/fragment_variables"
require "../syntax/expansion_locals"
require "./binding"
require "./body_facts"
require "./memos"
require "./methods"
require "./resolution"
require "./typer"
require "./visit"

module Heucristic
  module Resolve
    class MacroExpansions
      record Expanded, tree : Crystal::ASTNode, isolated : Syntax::ExpansionLocals::Isolated

      def initialize(
        @workspace : Index::Workspace,
        @methods : Methods,
        @memos : Memos,
        @typer : Typer,
      ) : Nil
      end

      def result(
        call : Crystal::Call,
        frame : Frame,
        outcome : Unknown,
        receiver : Resolved,
        shape : Methods::CallShape,
      ) : Resolution
        context = frame.context
        return outcome unless outcome.reason.unresolved_name?
        annotated = inside_annotation(call, context)
        return annotated if annotated

        inherited = @methods.class_macros(receiver, shape)
        if Index::MacroCall.like?(call, @workspace) || !inherited.empty?
          return expansion(call, frame)
        end
        return outcome unless call.obj.nil?

        owner = Index::MacroCall.enclosing(context.ancestors, @workspace)
        return outcome unless owner

        detail = "`#{call.name}` sits inside the `#{owner.name}` macro, which decides what it means"
        Unknown.new(:macro, detail)
      end

      def inside_annotation(call : Crystal::Call, context : Syntax::Context) : Unknown?
        return unless context.ancestors.any?(Crystal::Annotation)

        detail = "`#{call.name}` sits inside an annotation, whose arguments only macros read"
        Unknown.new(:macro, detail)
      end

      def expansion(call : Crystal::Call, frame : Frame) : Resolution
        expanded = expanded_result(call, frame)
        return expanded if expanded

        Unknown.new(:macro, "`#{call.name}` is a macro and its expansion is not typed")
      end

      def assigning(name : String, context : Syntax::Context, facts : BodyFacts?) : String?
        path = context.path
        return unless path && facts

        assigners = @memos.macro_assigned[facts.object_id] ||= assigners(facts, context, path)
        assigners[name]?
      end

      def tails(
        call : Crystal::Call,
        context : Syntax::Context,
      ) : Array(Index::MacroTail::Tail)?
        location = call.name_location
        path = context.path
        return unless location && path

        found = @workspace.expansion(path, location.line_number, location.column_number)
        return unless found && found.name == call.name
        return [Index::MacroTail::Leaves.new] of Index::MacroTail::Tail if found.ending.leaves?

        expanded = expansion_of(call, found, context, path)
        case expanded
        in Expanded       then Index::MacroTail.of_tree(expanded.tree)
        in Syntax::Broken then [Index::MacroTail::Open.new] of Index::MacroTail::Tail
        end
      end

      private def expanded_result(call : Crystal::Call, frame : Frame) : Resolution?
        context = frame.context
        location = call.name_location
        path = context.path
        return unless location && path

        found = @workspace.expansion(path, location.line_number, location.column_number)
        return unless found && found.name == call.name

        key = ExpansionVisit.new(path, location.line_number, location.column_number, call.name)
        return key.cycle if frame.visiting.includes?(key)

        expanded = expansion_of(call, found, context, path)
        if expanded.is_a?(Syntax::Broken)
          detail = "the expansion of `#{call.name}` does not parse: #{expanded.message}"
          return Unknown.new(:macro, detail)
        end

        tree = expanded.tree
        statements = tree.is_a?(Crystal::Expressions) ? tree.expressions : [tree]
        last = statements.last?
        return TypeRef.of(:nil) unless last

        inner = frame.visited(key)
        bound = bindings(statements, expanded.isolated, call, inner)
        @typer.type_of(tuple_of(last), inner.with_locals(frame.locals + bound))
      end

      private def tuple_of(node : Crystal::ASTNode) : Crystal::ASTNode
        return node unless node.is_a?(Crystal::Call) && node.name == "new"
        return node unless node.block.nil? && node.named_args.nil?
        return node if node.args.empty?
        return node if node.args.any?(Crystal::Splat)

        receiver = node.obj
        return node unless receiver.is_a?(Crystal::Path) && receiver.names == ["Tuple"]

        Crystal::TupleLiteral.new(node.args)
      end

      private def expansion_of(
        call : Crystal::Call,
        found : Index::MacroExpansion,
        context : Syntax::Context,
        path : String,
      ) : Expanded | Syntax::Broken
        @memos.expanded[call.object_id] ||= expand(call, found, context, path)
      end

      private def expand(
        call : Crystal::Call,
        found : Index::MacroExpansion,
        context : Syntax::Context,
        path : String,
      ) : Expanded | Syntax::Broken
        definition = context.def_node
        at = call.location || Crystal::Location.new(path, 1, 1)
        variables = Syntax::FragmentVariables.before(at, definition, context.ancestors.first?)
        place = Syntax::FragmentPlace.of(definition)
        tree = Syntax.parse_fragment(found.source, path, at, place, variables)
        return tree if tree.is_a?(Syntax::Broken)

        Expanded.new(tree, Syntax::ExpansionLocals.isolate(tree))
      end

      private def bindings(
        statements : Array(Crystal::ASTNode),
        isolated : Syntax::ExpansionLocals::Isolated,
        call : Crystal::Call,
        frame : Frame,
      ) : Array(Binding)
        bound = Array(Binding).new(isolated.names.size)
        isolated.nested.each do |name|
          detail = "`#{name.lchop(Syntax::ExpansionLocals::PREFIX)}` is assigned inside the " \
                   "expansion of `#{call.name}` where flow decides its type"
          bound << Binding.new(name, Unknown.new(:macro, detail))
        end
        isolated.typed.each do |typed|
          inner = frame.with_locals(frame.locals + bound)
          binding = case typed
                    in Crystal::TypeOf                   then type_of_binding(typed, inner)
                    in Syntax::ExpansionLocals::Straight then straight_binding(typed, inner)
                    end
          bound << binding unless isolated.nested.includes?(binding.name)
        end
        bound
      end

      private def type_of_binding(node : Crystal::TypeOf, frame : Frame) : Binding
        name = "typeof(#{node.expressions.join(", ")})"
        Binding.new(name, instance_of(@typer.type_of(node, frame)))
      end

      private def straight_binding(
        straight : Syntax::ExpansionLocals::Straight,
        frame : Frame,
      ) : Binding
        written = @typer.type_of(straight.written, frame)
        typed = straight.source.declared_type? ? instance_of(written) : written
        Binding.new(straight.target.name, typed)
      end

      private def instance_of(resolution : Resolution) : Resolution
        case resolution
        in MetaRef
          resolution.of
        in UnionRef
          members = resolution.members.map { |member| instance_of(member) }
          UnionRef.new(members)
        in TypeRef, TypeVar, ProgramRef, Unknown
          resolution
        end
      end

      private def assigners(
        facts : BodyFacts,
        context : Syntax::Context,
        path : String,
      ) : Hash(String, String)
        found = Hash(String, String).new
        facts.calls.each do |call|
          location = call.name_location
          next unless location

          expansion = @workspace.expansion(path, location.line_number, location.column_number)
          next unless expansion && expansion.name == call.name

          expanded = expansion_of(call, expansion, context, path)
          next if expanded.is_a?(Syntax::Broken)

          expanded.isolated.assigned.each { |assigned| found[assigned] ||= call.name }
        end
        found
      end
    end
  end
end
