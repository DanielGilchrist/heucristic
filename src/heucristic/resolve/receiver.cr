require "compiler/crystal/syntax"
require "../index/workspace"
require "../index/shims"
require "../index/evident"
require "../index/macro_call"
require "../syntax/argument_dependence"
require "../syntax/target"
require "../syntax/type_reader"
require "./type_vars"
require "./types"
require "./methods"
require "./macro_precedence"
require "./precision"
require "./unify"
require "./render"
require "./body_facts"
require "./macro_branch"
require "./class_reach"
require "./memos"
require "./visit"
require "./frame"
require "./unions"
require "./narrowing"
require "./block_inputs"
require "./macro_expansions"
require "./dispatch"
require "./instance_var_types"
require "./literal_target"
require "./loop_passes"
require "./repeated"
require "./local_declarations"
require "./not_declared"
require "./special"
require "./local_assignments"
require "./flow"
require "./call_exits"
require "./escapes"
require "./proc_returns"
require "../syntax/yield_sites"
require "../syntax"
require "../syntax/defined_variables"
require "../syntax/expansion_locals"

require "../syntax/well_known"

module Heucristic
  module Resolve
    class Receiver
      include BlockInputs::Typer
      include Dispatch::Typer

      DEPTH_LIMIT = 48
      MEMO_PASSES =  4

      WIDENING_PASSES = 4

      BE_NIL_EXPECTATION = Index::Public.new("Spec::BeNilExpectation")

      alias Verdict = MacroPrecedence::Verdict

      record Unscoped

      record CallKey,
        call : UInt64,
        ancestors : Int32,
        first_ancestor : UInt64,
        last_ancestor : UInt64,
        blocks : Int32,
        last_block : UInt64 do
        def self.of(call : Crystal::Call, context : Syntax::Context) : CallKey
          new(
            call.object_id,
            context.ancestors.size,
            context.ancestors.first?.try(&.object_id) || 0_u64,
            context.ancestors.last?.try(&.object_id) || 0_u64,
            context.blocks.size,
            context.blocks.last?.try(&.object_id) || 0_u64,
          )
        end
      end

      record ConstructionKey, call : CallKey, visiting : Array(Visit)

      record TypedValue, node : Crystal::ASTNode, result : Resolution

      record LoopKey, name : String, loop : UInt64, read : Flow::LoopRead

      record CachedCall, node : Crystal::Call, context : Syntax::Context, result : Resolution

      record Site,
        block : Crystal::Block?,
        frame : Frame,
        named : Array(Binding) = Array(Binding).new,
        block_arg : Crystal::ASTNode? = nil,
        class_reach : ClassReach = ClassReach::Exact,
        precision : Precision = Precision::Exact do
        NONE = new(
          nil,
          Frame.of(Syntax::Context.new(Array(Index::Identity).new, Array(String).new, nil)),
        )

        def context : Syntax::Context
          frame.context
        end

        def locals : Array(Binding)
          frame.locals
        end

        def visiting : Array(Visit)
          frame.visiting
        end
      end

      COMPARISONS = {"<", "<=", ">", ">="}

      def self.chained_comparison?(call : Crystal::Call) : Bool
        return false unless COMPARISONS.includes?(call.name)

        inner = call.obj
        inner.is_a?(Crystal::Call) && COMPARISONS.includes?(inner.name) && inner.args.size == 1
      end

      def initialize(
        @workspace : Index::Workspace,
        @shims : Index::Shims,
        @types : Types,
        @methods : Methods,
      ) : Nil
        @precedence = MacroPrecedence.new(@workspace, @methods)
        @depth = 0
        @memos = Memos.new
        @unions = Unions.new(@types)
        @narrowing = Narrowing.new(@types, @methods, @unions)
        @depth_exhausted = 0
        @loop_passes = LoopPasses.new
        @literals = LiteralTarget.new(@methods)
      end

      def proven : Proven
        Proven.new(@workspace, @shims, @types, @methods)
      end

      def reaches_overrides?(site : Site) : Bool
        true
      end

      def result_of(call : Crystal::Call, frame : Frame) : Resolution
        without_foreign_vars(called(call, frame), frame.context)
      end

      private def without_foreign_vars(
        result : Resolution,
        context : Syntax::Context,
      ) : Resolution
        return result unless TypeVars.any?(result)

        foreign = TypeVars.in(result).uniq!.reject { |name| type_var_in?(name, context) }
        return result if foreign.empty?

        bindings = foreign.map do |name|
          Binding.new(name, Unknown.new(:free_variable, "nothing here says what #{name} is"))
        end
        scope = Scope.new(Index::TopLevel.new, Array(String).new, bindings)
        @unions.rebind(result, scope)
      end

      private def type_var_in?(name : String, context : Syntax::Context) : Bool
        free_vars = context.def_node.try(&.free_vars)
        return true if context.type_vars.includes?(name) || free_vars.try(&.includes?(name))

        context.enclosing.any? { |identity| @types.type_vars_of(identity).includes?(name) }
      end

      private def called(call : Crystal::Call, frame : Frame) : Resolution
        if frame.locals.empty? && !frame.visiting.empty? &&
           Syntax::WellKnown::New.named?(call.name)
          return constructed_result(call, frame.context, frame.visiting)
        end

        return computed_result(call, frame) unless frame.untracked?

        key = CallKey.of(call, frame.context)
        cached = @memos.call_results[key]?
        return cached.result if cached && cached.context.same_as?(frame.context)

        exhausted = @depth_exhausted
        result = computed_result(call, frame)
        if exhausted == @depth_exhausted && !unsettled?(result)
          @memos.call_results[key] = CachedCall.new(call, frame.context, result)
        end
        result
      end

      def macro_precedence(
        call : Crystal::Call,
        context : Syntax::Context,
      ) : MacroPrecedence::Verdict
        return Verdict::Def if !call.obj.nil? || @workspace.macros(call.name).empty?
        return Verdict::Undecided unless yield_scope(context).is_a?(Unscoped)

        @precedence.verdict(call, implicit_self(context), context.path)
      end

      def forwarded_receiver(receiver : Resolved) : Resolution?
        dispatch.forwarded_receiver(receiver)
      end

      def select_action(call : Crystal::Call, context : Syntax::Context) : Crystal::Call?
        return unless context.select_condition?(call)

        Crystal::Call.new(call.obj, select_action_name(call.name), call.args)
      end

      def shape_of(call : Crystal::Call, context : Syntax::Context) : Methods::CallShape
        shape_of(call, Frame.of(context))
      end

      def shape_of(call : Crystal::Call, frame : Frame) : Methods::CallShape
        arguments = Array(Methods::CallShape::Argument).new(call.args.size)
        call.args.each do |argument|
          type = type_of(argument, frame)
          arguments << Methods::CallShape::Argument.new(type, Precision.of(argument))
        end
        named = Array(Binding).new
        call.named_args.try &.each do |argument|
          value = type_of(argument.value, frame)
          named << Binding.new(argument.name, value)
        end
        Methods::CallShape.new(
          call.name,
          call.args.size,
          blocky?(call),
          arguments,
          named,
          call.obj.nil?,
          frame.context.path,
        )
      end

      def of_call(call : Crystal::Call, context : Syntax::Context) : Resolution
        of_call(call, Frame.of(context))
      end

      def of_call(call : Crystal::Call, frame : Frame) : Resolution
        receiver = call.obj
        return implicit_receiver(call, frame.context) unless receiver

        type_of(receiver, frame)
      end

      def yield_scope(context : Syntax::Context) : Resolution | Unscoped
        context.blocks.reverse_each do |block_call|
          next if opaque_block?(block_call)

          scope = @memos.yield_scopes[block_call.object_id]? || begin
            computed = block_scope(block_call, context)
            if computed.is_a?(Unscoped) || !unsettled?(computed)
              @memos.yield_scopes[block_call.object_id] = computed
            end
            computed
          end
          return scope unless scope.is_a?(Unscoped)
        end
        Unscoped.new
      end

      def variable(name : String, context : Syntax::Context) : Resolution
        assigned = assigned_value(name, context)
        return assigned if assigned

        variable(name, Frame.of(context))
      end

      def instance_var(name : String, context : Syntax::Context) : Resolution
        instance_var_types.of(name, context, Array(Visit).new)
      end

      def resolved(type : Syntax::TypeReader::Outcome, context : Syntax::Context) : Resolution
        @types.resolve(type, Scope.of(context))
      end

      def declared_instance_var(
        name : String,
        context : Syntax::Context,
      ) : Resolution | NotDeclared
        instance_var_types.declared(name, context)
      end

      def declared_local(name : String, context : Syntax::Context) : Resolution | NotDeclared
        definition = context.def_node
        scopes = context.ancestors.empty? && definition ? [definition] : context.ancestors
        declaration = LocalDeclarations.find(scopes, name)
        case declaration
        in LocalDeclaration then written(declaration.declared_type, context)
        in NotDeclared      then declaration
        end
      end

      def return_type(
        entry : Index::Def,
        receiver : Resolved,
        arguments : Array(Resolution) = Array(Resolution).new,
        site : Site = Site::NONE,
      ) : Resolution
        receiver = owning(entry, receiver)
        constructed = constructed_type(entry, receiver, arguments, site)
        return constructed if constructed

        special = Special.for(entry)
        if special
          answer = special_type(special, entry, receiver, arguments, site)
          return answer if answer
        end

        restriction = entry.return_type
        case restriction
        in Index::Unrestricted
          unrestricted_type(entry, special, receiver, arguments, site)
        in Syntax::TypeReader::Unsupported
          Unknown.new(:unsupported, restriction.source)
        in Syntax::Type
          declared = restricted_type(restriction, entry, special, receiver, arguments, site)
          entry.assigns_argument? ? assigned_value(declared, arguments) : declared
        end
      end

      def annotated(entry : Index::Def) : Index::Def
        @shims.find(entry) || entry
      end

      def parameters(
        entry : Index::Def,
        receiver : Resolved,
        arguments : Array(Resolution),
        site : Site = Site::NONE,
      ) : Array(Index::Parameter)
        scope = return_scope(entry, owning(entry, receiver), arguments, site)
        return entry.parameters if scope.is_a?(Unknown)

        entry.parameters.map do |parameter|
          restriction = parameter.restriction
          text = restriction.is_a?(Syntax::Type) ? Render.type(restriction, scope, @types) : nil
          parameter.rendered(text)
        end
      end

      def signature(
        entry : Index::Def,
        receiver : Resolved,
        arguments : Array(Resolution),
        site : Site,
      ) : String
        receiver = owning(entry, receiver)
        return entry.signature if return_scope(entry, receiver, arguments, site).is_a?(Unknown)

        parameters = parameters(entry, receiver, arguments, site)
        returning = return_type(entry, receiver, arguments, site)
        receiver_name = entry.receiver.metaclass? ? "self" : nil
        Index::Signature.render(receiver_name, entry.name, parameters) do |io|
          io << " : " << returning if returning.is_a?(Resolved)
        end
      end

      def implementations(receiver : Resolved, shape : Methods::CallShape) : Array(Index::Def)
        found = @methods.dispatch(receiver, shape)
        return found if found.empty? || !receiver.is_a?(TypeRef)

        if @workspace.module?(receiver.identity)
          return found if @methods.generic?(receiver) && found.none?(&.abstract_def)

          @methods.concrete_includers(receiver, shape.caller_path).each do |includer|
            found.concat(@methods.overloads(includer, shape).all.reject(&.abstract_def))
          end
          return found.uniq!
        end

        @methods.dispatched_subclasses(receiver, shape.caller_path).each do |below|
          next unless dispatch.overridden?(below, receiver, shape)

          found.concat(@methods.overloads(below, shape).all.reject(&.abstract_def))
        end
        found.uniq!
      end

      def super_targets(call : Crystal::Call, context : Syntax::Context) : Array(Index::Def)
        receiver = of_call(call, context)
        definition = context.def_node
        owner = context.owner
        unless receiver.is_a?(Resolved) && definition && owner.is_a?(Index::Identity)
          return Array(Index::Def).new
        end

        shape = shape_of(call, context)
        @methods.lookup_super(receiver, owner, parent_call(call, shape, definition))
      end

      def dispatch : Dispatch
        @dispatch ||= Dispatch.new(@workspace, @methods, @shims, @unions, self)
      end

      def invalidate : Nil
        @memos.clear
      end

      def forget(path : String) : Nil
        @memos.forget(path)
      end

      def focus(path : String?) : Nil
        @memos.focus(path)
      end

      def remembered_exit(
        call : Crystal::Call,
        context : Syntax::Context,
        visiting : Array(Visit),
        & : Resolution -> Bool
      ) : Bool
        answers = exit_answers(call)
        cached = answers.try(&.[call.object_id]?)
        return cached unless cached.nil?

        receiver = of_call(call, Frame.new(context, Array(Binding).new, visiting))
        answer = yield receiver
        answers[call.object_id] = answer if answers && !unsettled?(receiver)
        answer
      end

      def macro_leaves?(call : Crystal::Call, context : Syntax::Context) : Bool
        expanded = macro_expansions.tails(call, context)
        return expanded.all? { |tail| leaves?(tail, Set(String).new) } if expanded
        return false if @workspace.macros(call.name).empty?

        macro_precedence(call, context).macro? && macros_leave?(call.name, Set(String).new)
      end

      def no_return?(entry : Index::Def) : Bool
        no_return?(entry, Array(Visit).new)
      end

      def narrowing_steps(name : String, context : Syntax::Context) : Array(Flow::Step)
        exits = exits_for(context, Array(Visit).new)
        Flow.steps(name, context.ancestors, exits, facts_for(context))
      end

      def typed(node : Crystal::ASTNode, context : Syntax::Context) : Resolution
        type_of(node, Frame.of(context))
      end

      def type_of(entry : Index::Constant) : Resolution
        constant_type(entry, Array(Visit).new)
      end

      def type_of(
        node : Crystal::ASTNode,
        context : Syntax::Context,
        visiting : Array(Visit),
        locals : Array(Binding),
      ) : Resolution
        type_of(node, Frame.new(context, locals, visiting))
      end

      def type_of(node : Crystal::ASTNode, frame : Frame) : Resolution
        if @depth >= DEPTH_LIMIT
          @depth_exhausted += 1
          return Unknown.new(:too_deep, "typing `#{node}` needs more than #{DEPTH_LIMIT} steps")
        end

        @depth += 1
        begin
          typed(node, frame)
        ensure
          @depth -= 1
        end
      end

      def scope_of(
        entry : Index::Def,
        receiver : Resolved,
        arguments : Array(Resolution),
        site : Site,
      ) : Scope | Unknown
        return_scope(entry, receiver, arguments, site)
      end

      def call_on(receiver : Resolved, shape : Methods::CallShape) : Resolution
        dispatch.result(receiver, shape)
      end

      private def leaves?(tail : Index::MacroTail::Tail, seen : Set(String)) : Bool
        case tail
        in Index::MacroTail::Leaves then true
        in Index::MacroTail::Calls
          KnownExits::NAMES.includes?(tail.name) || macros_leave?(tail.name, seen)
        in Index::MacroTail::Open then false
        end
      end

      private def macros_leave?(name : String, seen : Set(String)) : Bool
        return false if seen.includes?(name)

        macros = @workspace.macros(name)
        within = seen | Set{name}
        !macros.empty? && macros.all?(&.tails.all? { |tail| leaves?(tail, within) })
      end

      private def no_return?(entry : Index::Def, visiting : Array(Visit)) : Bool
        restriction = entry.return_type
        if restriction.is_a?(Index::Unrestricted)
          shim = @shims.find(entry)
          restriction = shim.return_type if shim
        end
        if restriction.is_a?(Syntax::Named) && restriction.names == [CoreType::NoReturn.type_name]
          return true
        end

        tail = entry.exit_call
        return false unless tail
        return true if KnownExits.new.terminates?(Crystal::Call.new(nil, tail))
        return false if visiting.includes?(DefVisit.of(entry))

        owner = entry.owner
        return false unless owner.is_a?(Index::Identity)

        callees = @methods.named_on(TypeRef.new(owner, Array(Resolution).new), tail)
        deeper = visiting + [DefVisit.of(entry)]
        !callees.empty? && callees.all? { |callee| no_return?(callee, deeper) }
      end

      private def case_subject(node : Crystal::ImplicitObj, frame : Frame) : Resolution
        ancestors = frame.context.ancestors
        index = ancestors.rindex(&.is_a?(Crystal::Case))
        enclosing = index ? ancestors[index] : nil
        subject = enclosing.is_a?(Crystal::Case) ? enclosing.cond : nil
        unless index && enclosing.is_a?(Crystal::Case) && subject
          return Unknown.new(:unsupported, "an implicit object outside a case")
        end
        if subject.is_a?(Crystal::Expressions) && subject.expressions.size == 1
          subject = subject.expressions[0]
        end

        current = type_of(subject, frame)
        return current if subject.is_a?(Crystal::InstanceVar)

        tested_before(node, enclosing, ancestors[index + 1]?).each do |type|
          current = @narrowing.typed_as(current, [type], false, frame.context)
        end
        current
      end

      private def tested_before(
        node : Crystal::ImplicitObj,
        enclosing : Crystal::Case,
        branch : Crystal::ASTNode?,
      ) : Array(Crystal::ASTNode)
        types = Array(Crystal::ASTNode).new
        enclosing.whens.each do |tested|
          tested.conds.each do |cond|
            return types if tested.same?(branch) && root_of(cond).same?(node)

            Flow.tested_type(cond).try { |type| types << type }
          end
          return types if tested.same?(branch)
        end
        types
      end

      private def root_of(node : Crystal::ASTNode) : Crystal::ASTNode
        current = node
        while current.is_a?(Crystal::Call) && (obj = current.obj)
          current = obj
        end
        current
      end

      private def super_result(
        call : Crystal::Call,
        receiver : Resolved,
        shape : Methods::CallShape,
        site : Site,
      ) : Resolution
        definition = site.context.def_node
        owner = site.context.owner
        unless definition && owner.is_a?(Index::Identity)
          return Unknown.new(:no_annotation, "super outside a method")
        end

        defs = @methods.lookup_super(receiver, owner, parent_call(call, shape, definition))
        if defs.empty?
          if Syntax::WellKnown::Initialize.named?(definition.name) && shape.given.zero?
            return TypeRef.of(:nil)
          end
          return Unknown.new(:unresolved_name, "no `#{definition.name}` above #{owner}")
        end

        results = Array(Resolution).new(defs.size)
        defs.each { |entry| results << return_type(entry, receiver, shape.types, site) }
        distinct = results.uniq
        return distinct[0] if distinct.size == 1

        Unknown.new(:ambiguous, "#{defs.size} overloads of `super` do not agree on a type")
      end

      private def select_action_name(name : String) : String
        if name.ends_with?('!')
          "#{name[0...-1]}_select_action!"
        elsif name.ends_with?('?')
          "#{name[0...-1]}_select_action?"
        else
          "#{name}_select_action"
        end
      end

      private def blocky?(call : Crystal::Call) : Bool
        !call.block.nil? || !call.block_arg.nil?
      end

      private def case_value(
        node : Crystal::Case,
        frame : Frame,
      ) : Resolution
        branches = Array(Resolution).new(node.whens.size + 1)
        node.whens.each do |branch|
          inner = frame.context.inside(node, branch).inside(branch.body)
          branches << type_of(branch.body, frame.within(inner))
        end
        otherwise = node.else
        if otherwise
          branches << type_of(otherwise, frame.inside(node, otherwise))
        elsif !node.exhaustive?
          branches << TypeRef.of(:nil)
        end
        @unions.union(branches)
      end

      private def select_value(
        node : Crystal::Select,
        frame : Frame,
      ) : Resolution
        branches = Array(Resolution).new(node.whens.size + 1)
        node.whens.each do |branch|
          inner = frame.context.inside(node, branch).inside(branch.body)
          branches << type_of(branch.body, frame.within(inner))
        end
        if (otherwise = node.else)
          branches << type_of(otherwise, frame.inside(node, otherwise))
        end
        @unions.union(branches)
      end

      private def rescued_value(
        node : Crystal::ExceptionHandler,
        frame : Frame,
      ) : Resolution
        branches = Array(Resolution).new
        normal = node.else || node.body
        branches << type_of(normal, frame.inside(node, normal))
        node.rescues.try &.each do |handler|
          inner = frame.context.inside(node, handler).inside(handler.body)
          branches << type_of(handler.body, frame.within(inner))
        end
        @unions.union(branches)
      end

      private def op_assigned(
        node : Crystal::OpAssign,
        frame : Frame,
      ) : Resolution
        current = type_of(node.target, frame)
        value = type_of(node.value, frame)
        if node.op == "||"
          present = @narrowing.truthy(current)
          return value if present.is_a?(TypeRef) && present.is?(:nil)

          return @unions.union([present, value] of Resolution)
        end
        return @unions.union([@narrowing.falsey(current), value] of Resolution) if node.op == "&&"
        return current if current.is_a?(Unknown)

        dispatch.result(current, Methods::CallShape.of_types(node.op, [value] of Resolution, false))
      end

      private def hash_literal(
        node : Crystal::HashLiteral,
        frame : Frame,
      ) : Resolution
        name = node.name
        return named_hash(node, name, frame) if name

        if node.entries.empty?
          return Unknown.new(:no_annotation, "an empty hash literal needs `of K => V`")
        end

        parts = entry_types(node, frame)
        return parts if parts.is_a?(Unknown)

        TypeRef.of(:hash, parts)
      end

      private def entry_types(
        node : Crystal::HashLiteral,
        frame : Frame,
      ) : Array(Resolution) | Unknown
        keys = Array(Resolution).new(node.entries.size)
        values = Array(Resolution).new(node.entries.size)
        node.entries.each do |entry|
          keys << type_of(entry.key, frame)
          values << type_of(entry.value, frame)
        end
        key = @unions.union(keys)
        return key if key.is_a?(Unknown)
        value = @unions.union(values)
        return value if value.is_a?(Unknown)

        [key, value] of Resolution
      end

      private def yielded_result(context : Syntax::Context) : Resolution
        definition = context.def_node
        return Unknown.new(:no_annotation, "yield outside any method") unless definition

        block_arg = definition.block_arg
        restriction = block_arg.try(&.restriction)
        output = restriction.is_a?(Crystal::ProcNotation) ? restriction.output : nil
        unless output
          return Unknown.new(
            :no_annotation, "the block of #{definition.name} has no declared result type"
          )
        end

        written(output, context)
      end

      private def exits_for(context : Syntax::Context, visiting : Array(Visit)) : CallExits
        CallExits.new(@methods, implicit_self(context), self, context, visiting)
      end

      private def exit_answers(call : Crystal::Call) : Hash(UInt64, Bool)?
        filename = call.location.try(&.filename)
        return unless filename.is_a?(String)

        @memos.exit_answers(filename)
      end

      private def owning(entry : Index::Def, receiver : Resolved) : Resolved
        owner = entry.owner
        return receiver unless owner.is_a?(Index::Identity) && receiver.is_a?(TypeRef)
        return receiver if receiver.identity == owner || @workspace.module?(receiver.identity)

        chain = @types.ancestors(receiver.identity)
        return receiver if chain.is_a?(Array(Index::Identity)) && chain.includes?(owner)

        TypeRef.new(owner, Array(Resolution).new)
      end

      private def labelled_element_at(receiver : TypeRef, call : Crystal::Call) : Resolution?
        return unless call.name.in?("[]", "[]?") && call.args.size == 1

        key = call.args[0]
        case key
        when Crystal::SymbolLiteral, Crystal::StringLiteral
          labelled_element(receiver, call, key.value)
        when Crystal::Path, Crystal::Splat then nil
        else                                    any_labelled_element(receiver, call)
        end
      end

      private def labelled_element(
        receiver : TypeRef,
        call : Crystal::Call,
        key : String,
      ) : Resolution
        index = receiver.labels.index(key)
        member = index ? receiver.arguments[index]? : nil
        return member || TypeRef.of(:nil) if call.name == "[]?"

        member || Unknown.new(:unresolved_name, "no key #{key.inspect} in #{receiver}")
      end

      private def any_labelled_element(receiver : TypeRef, call : Crystal::Call) : Resolution
        return @unions.union(receiver.arguments) unless call.name == "[]?"

        @unions.union(receiver.arguments + [TypeRef.of(:nil)])
      end

      private def tuple_element_at(receiver : TypeRef, call : Crystal::Call) : Resolution?
        return unless call.name.in?("[]", "[]?") && call.args.size == 1
        return if receiver.arguments.empty?

        literal = call.args[0]
        if literal.is_a?(Crystal::RangeLiteral)
          return call.name == "[]" ? tuple_slice(receiver, literal) : nil
        end
        return unless literal.is_a?(Crystal::NumberLiteral)

        index = literal.value.to_i?
        return unless index

        member = receiver.arguments[index]?
        return member || TypeRef.of(:nil) if call.name == "[]?"

        member || Unknown.new(:unresolved_name, "#{receiver} has no element #{index}")
      end

      private def tuple_slice(receiver : TypeRef, range : Crystal::RangeLiteral) : Resolution?
        size = receiver.arguments.size
        first = literal_index(range.from, size, 0)
        last = literal_index(range.to, size, size - 1)
        return unless first && last

        last -= 1 if range.exclusive?
        return if first < 0 || first > size || last >= size
        TypeRef.of(:tuple, receiver.arguments[first..last])
      end

      private def literal_index(node : Crystal::ASTNode, size : Int32, open : Int32) : Int32?
        return open if node.is_a?(Crystal::Nop)
        return unless node.is_a?(Crystal::NumberLiteral)

        index = node.value.to_i?
        return unless index

        index < 0 ? size + index : index
      end

      private def dug(
        name : String,
        receiver : Resolved,
        arguments : Array(Resolution),
        site : Site,
      ) : Resolution?
        return if arguments.empty? || arguments.any?(Unknown)

        value = dug_value(receiver)
        return value if value.nil? || arguments.size == 1

        call = Methods::CallShape.of_types(name, arguments[1..], false)
        diggable = value.is_a?(UnionRef) ? value.members.reject(&.==(TypeRef.of(:nil))) : [value]
        results = Array(Resolution).new(diggable.size)
        diggable.each do |member|
          return member if member.is_a?(Unknown)

          results << dispatch.result(member, call, site)
        end
        @unions.union(results)
      end

      private def dug_value(receiver : Resolved) : Resolution?
        return unless receiver.is_a?(TypeRef)
        return receiver.arguments[0]? if receiver.is?(:array)

        receiver.arguments[1]? if receiver.is?(:hash)
      end

      private def quotient_and_modulus(
        receiver : Resolved,
        arguments : Array(Resolution),
      ) : Resolution
        quotient = arithmetic(receiver, "//", arguments)
        return quotient if quotient.is_a?(Unknown)

        floored = arithmetic(quotient, "floor", Array(Resolution).new)
        return floored if floored.is_a?(Unknown)

        modulus = arithmetic(receiver, "%", arguments)
        return modulus if modulus.is_a?(Unknown)

        TypeRef.of(:tuple, [floored, modulus] of Resolution)
      end

      private def arithmetic(
        receiver : Resolved,
        name : String,
        arguments : Array(Resolution),
      ) : Resolution
        dispatch.result(receiver, Methods::CallShape.of_types(name, arguments, false))
      end

      private def tuple_reversed(receiver : Resolved) : Resolution?
        members = tuple_members(receiver)
        TypeRef.of(:tuple, members.reverse) if members
      end

      private def tuple_joined(
        receiver : Resolved,
        arguments : Array(Resolution),
      ) : Resolution?
        members = tuple_members(receiver)
        other = arguments[0]?
        return if members.nil? || !other.is_a?(TypeRef)

        added = tuple_members(other)
        TypeRef.of(:tuple, members + added) if added
      end

      private def random_value(arguments : Array(Resolution)) : Resolution?
        limit = arguments[0]?
        case limit
        in MetaRef
          chosen = limit.of
          chosen if integer?(chosen)
        in TypeRef
          return limit if number?(limit)

          first = limit.arguments[0]? if limit.is?(:range)
          first if first && number?(first) && first == limit.arguments[1]?
        in UnionRef, TypeVar, ProgramRef, Unknown, Nil then nil
        end
      end

      private def number?(type : Resolution) : Bool
        type.is_a?(TypeRef) && (type.core.try(&.numeric?) || false)
      end

      private def integer?(type : Resolution) : Bool
        type.is_a?(TypeRef) && number?(type) && !type.core.try(&.float?)
      end

      private def assigned_value(
        declared : Resolution,
        arguments : Array(Resolution),
      ) : Resolution
        argument = arguments[0]?
        return declared unless argument

        allowed = UnionRef.members_of(declared)
        kept = UnionRef.members_of(argument).all? do |member|
          member.is_a?(TypeRef) && allowed.any? do |type|
            type.is_a?(TypeRef) && @methods.literal_fit(type, member).own?
          end
        end
        kept ? argument : declared
      end

      private def constructed_type(
        entry : Index::Def,
        receiver : Resolved,
        arguments : Array(Resolution),
        site : Site,
      ) : Resolution?
        return unless receiver.is_a?(MetaRef)

        instance = receiver.of
        if Syntax::WellKnown::Initialize.named?(entry.name)
          return applied(entry, receiver, arguments, site) || instance
        end

        proc_class = instance.is_a?(TypeRef) && instance.is?(:proc)
        return unless proc_class && Syntax::WellKnown::New.named?(entry.name)

        receiver.of if entry.return_type.is_a?(Index::Unrestricted)
      end

      private def applied(
        entry : Index::Def,
        receiver : MetaRef,
        arguments : Array(Resolution),
        site : Site,
      ) : TypeRef?
        instance = receiver.of
        return unless instance.is_a?(TypeRef) && @types.unapplied_generic?(instance)
        return if entry.owner != instance.identity || @types.splat_index_of(instance.identity)

        scope = return_scope(entry, receiver, arguments, site)
        return if scope.is_a?(Unknown)

        type_vars = @types.type_vars_of(instance.identity)
        values = Array(Resolution).new(type_vars.size)
        type_vars.each do |name|
          value = scope.bound(name)
          return if value.nil? || value.is_a?(Unknown)

          values << value
        end
        TypeRef.new(instance.identity, values)
      end

      private def always_built(receiver : MetaRef, entry : Index::Def) : Resolution?
        instance = receiver.of
        return if @types.unapplied_generic?(instance)

        constructors = @methods.named_on(receiver, entry.name)
        reached = Array(Index::Def).new
        pending = [entry]
        while (candidate = pending.pop?)
          next if reached.includes?(candidate)
          return unless builds?(candidate, receiver)

          reached << candidate
          pending.concat(constructed_by(candidate, constructors))
        end
        instance
      end

      private def constructed_by(
        entry : Index::Def,
        constructors : Array(Index::Def),
      ) : Array(Index::Def)
        construction = entry.construction
        case construction
        in Index::Construction::Elsewhere  then return Array(Index::Def).new
        in Index::Construction::ThroughAny then return constructors
        in Index::Construction::Through
          unknown = Unknown.new(:no_annotation, "an argument")
          named = construction.names.map { |name| Binding.new(name, unknown) }
          shape = Methods::CallShape.new(entry.name, construction.given, false, named: named)
        end
        accepting = constructors.select { |candidate| shape.accepts?(candidate) }
        accepting.empty? ? constructors : accepting
      end

      private def builds?(entry : Index::Def, receiver : MetaRef) : Bool
        return true if Syntax::WellKnown::Initialize.named?(entry.name)

        restriction = annotated(entry).return_type
        case restriction
        in Index::Unrestricted             then entry.constructs?
        in Syntax::TypeReader::Unsupported then false
        in Syntax::Type
          scope = owner_scope(entry, receiver)
          !scope.is_a?(Unknown) && @types.resolve(restriction, scope) == receiver.of
        end
      end

      private def special_type(
        special : Special,
        entry : Index::Def,
        receiver : Resolved,
        arguments : Array(Resolution),
        site : Site,
      ) : Resolution?
        case special
        in .object_class?  then class_of(receiver)
        in .enum_value?    then enum_base(receiver) if receiver.is_a?(TypeRef)
        in .array_compact? then compacted(receiver, :array) if receiver.is_a?(TypeRef)
        in .hash_compact?  then compacted(receiver, :hash) if receiver.is_a?(TypeRef)
        in .array_flatten? then flattened(receiver) if receiver.is_a?(TypeRef)
        in .proc_call?
          if receiver.is_a?(TypeRef)
            receiver.arguments.last? || Unknown.new(:unsupported, "a proc without a signature")
          end
        in .tuple_first?        then tuple_members(receiver).try(&.first?)
        in .tuple_last?         then tuple_members(receiver).try(&.last?)
        in .tuple_map?          then tuple_mapped(entry, receiver, arguments, site)
        in .tuple_reverse?      then tuple_reversed(receiver)
        in .tuple_plus?         then tuple_joined(receiver, arguments)
        in .dig?                then dug("dig", receiver, arguments, site)
        in .dig_or_nil?         then nilable_member(dug("dig?", receiver, arguments, site))
        in .number_divmod?      then quotient_and_modulus(receiver, arguments)
        in .random_rand?        then random_value(arguments)
        in .named_tuple_values? then labelled_values(receiver)
        in .named_tuple_keys?   then labelled_keys(receiver)
        in .named_tuple_to_h?   then labelled_hash(receiver)
        in .named_tuple_fetch?  then labelled_fetch(receiver, arguments, site)
        in .named_tuple_new?    then labelled_new(receiver, arguments, site)
        in .should_not?         then TypeRef.of(:no_return) if nil_asserted?(receiver, arguments)
        in .enumerable_zip?
          site.block ? each_result(receiver) : zipped(receiver, arguments, false)
        in .enumerable_zip_or_nil?
          site.block ? each_result(receiver) : zipped(receiver, arguments, true)
        in .enumerable_each_with_index? then each_result(receiver)
        in .enumerable_reject?          then rejected(receiver, arguments) unless site.block
        in .range_step?
          start = receiver.arguments[0]? if receiver.is_a?(TypeRef)
          stepped(start, arguments[0]?) if site.block.nil? && site.named.empty?
        in .steppable_step?
          by = site.named.find(&.name.==("by")).try(&.value)
          stepped_by(receiver, by) if by && site.block.nil?
        in .comparable_clamp? then clamped(receiver, arguments)
        in .enumerable_to_h?
          pairs = receiver.is_a?(MetaRef) ? extended_enumerable(receiver) : receiver
          pairs_to_hash(pairs) if pairs.is_a?(TypeRef) && !site.block
        in .enum_each?, .loop? then nil
        end
      end

      private def unrestricted_type(
        entry : Index::Def,
        special : Special?,
        receiver : Resolved,
        arguments : Array(Resolution),
        site : Site,
      ) : Resolution
        shim = @shims.find(entry)
        return return_type(shim, receiver, arguments, site) if shim

        looped = site.block
        return loop_result(looped, site) if special.try(&.loop?) && looped

        if receiver.is_a?(TypeRef) && arguments.empty? && !site.block
          known = Syntax::WellKnown.from_name(entry.name)
          return receiver if known && known.copies?
        end
        if (target = entry.forwards_to)
          return forwarded(entry, target, arguments, site)
        end
        if (read = entry.reads)
          value = instance_var_types.read(entry, read.name, site.visiting) do
            return_scope(entry, receiver, arguments, site)
          end
          return read.asserted ? @narrowing.truthy(value) : value
        end
        if entry.constructs? && receiver.is_a?(MetaRef)
          built = always_built(receiver, entry)
          return built if built
        end

        Unknown.new(
          :no_annotation,
          "#{entry.qualified} has no return type restriction",
          Unknown::MissingReturn.new(entry),
        )
      end

      private def restricted_type(
        restriction : Syntax::Type,
        entry : Index::Def,
        special : Special?,
        receiver : Resolved,
        arguments : Array(Resolution),
        site : Site,
      ) : Resolution
        scope = if argument_dependent?(restriction, entry, receiver)
                  return_scope(entry, receiver, arguments, site)
                else
                  owner_scope(entry, receiver)
                end
        return scope if scope.is_a?(Unknown)

        if special.try(&.enum_each?) && (yielded = enum_each(receiver, scope))
          return yielded
        end

        @types.resolve(restriction, scope)
      end

      private def argument_dependent?(
        restriction : Syntax::Type,
        entry : Index::Def,
        receiver : Resolved,
      ) : Bool
        return true if Syntax::ArgumentDependence.within?(restriction, entry.free_vars)

        owner = entry.owner
        return false unless receiver.is_a?(MetaRef) && owner.is_a?(Index::Identity)

        Syntax::ArgumentDependence.within?(restriction, @types.type_vars_of(owner))
      end

      private def class_of(receiver : Resolved) : Resolution?
        case receiver
        in TypeRef                       then MetaRef.new(receiver)
        in MetaRef                       then TypeRef.of(:class)
        in UnionRef, TypeVar, ProgramRef then nil
        end
      end

      private def tuple_members(receiver : Resolved) : Array(Resolution)?
        receiver.arguments if receiver.is_a?(TypeRef) && receiver.fixed_tuple?
      end

      private def nilable_member(member : Resolution?) : Resolution?
        @unions.union([member, TypeRef.of(:nil)] of Resolution) if member
      end

      private def tuple_mapped(
        entry : Index::Def,
        receiver : Resolved,
        arguments : Array(Resolution),
        site : Site,
      ) : Resolution?
        members = tuple_members(receiver)
        return if members.nil? || members.empty?

        scope = return_scope(entry, receiver, arguments, site)
        return scope if scope.is_a?(Unknown)

        mapped = scope.bound("U")
        return unless mapped

        TypeRef.of(:tuple, Array(Resolution).new(members.size, mapped))
      end

      private def labelled_values(receiver : Resolved) : Resolution?
        TypeRef.of(:tuple, receiver.arguments) if receiver.is_a?(TypeRef) && receiver.labelled?
      end

      private def labelled_keys(receiver : Resolved) : Resolution?
        return unless receiver.is_a?(TypeRef) && receiver.labelled?

        symbols = Array(Resolution).new(receiver.arguments.size) { TypeRef.of(:symbol) }
        TypeRef.of(:tuple, symbols)
      end

      private def labelled_hash(receiver : Resolved) : Resolution?
        return unless receiver.is_a?(TypeRef) && receiver.labelled?

        value = @unions.union(receiver.arguments)
        return value if value.is_a?(Unknown)

        TypeRef.of(:hash, [TypeRef.of(:symbol), value] of Resolution)
      end

      private def labelled_fetch(
        receiver : Resolved,
        arguments : Array(Resolution),
        site : Site,
      ) : Resolution?
        return unless receiver.is_a?(TypeRef) && receiver.labelled?

        default = arguments[1]?
        return if default.nil? || site.block

        @unions.union(receiver.arguments + [default])
      end

      private def labelled_new(
        receiver : Resolved,
        arguments : Array(Resolution),
        site : Site,
      ) : Resolution?
        return unless receiver.is_a?(MetaRef) && arguments.empty?

        built = receiver.of
        return built if built.is_a?(TypeRef) && built.labelled?

        return if site.named.empty?

        TypeRef.new(
          CoreType::NamedTuple.identity, site.named.map(&.value), site.named.map(&.name),
        )
      end

      private def zipped(
        receiver : Resolved,
        arguments : Array(Resolution),
        nilable : Bool,
      ) : Resolution
        return Unknown.new(:unsupported, "zip on #{receiver}") unless receiver.is_a?(TypeRef)

        element = element_of(receiver)
        return element if element.is_a?(Unknown)

        members = Array(Resolution).new(arguments.size + 1)
        members << element
        arguments.each do |argument|
          return argument if argument.is_a?(Unknown)
          return Unknown.new(:unsupported, "zip with #{argument}") unless argument.is_a?(TypeRef)

          other = element_of(argument)
          return other if other.is_a?(Unknown)

          nil_type = TypeRef.of(:nil)
          members << (nilable ? @unions.union([other, nil_type] of Resolution) : other)
        end
        TypeRef.of(:array, [TypeRef.of(:tuple, members)] of Resolution)
      end

      private def pairs_to_hash(receiver : TypeRef) : Resolution
        element = element_of(receiver)
        return element if element.is_a?(Unknown)
        unless element.is_a?(TypeRef) && element.fixed_tuple? && element.arguments.size == 2
          return Unknown.new(:no_annotation, "to_h needs elements typed as two-element tuples")
        end

        TypeRef.of(:hash, element.arguments)
      end

      private def extended_enumerable(receiver : MetaRef) : TypeRef?
        type = receiver.of
        return unless type.is_a?(TypeRef)

        scope = Scope.new(type.identity, @types.type_vars_of(type.identity))
        @workspace.mixins_of(type.identity).each do |mixin|
          target = mixin.target
          next unless mixin.kind.extend? && target.is_a?(Syntax::Type)

          resolved = @types.resolve_lexically(target, scope.at(mixin.path))
          next unless resolved.is_a?(TypeRef)
          return resolved unless element_of(resolved).is_a?(Unknown)
        end
        nil
      end

      private def element_of(collection : TypeRef) : Resolution
        bindings = @types.bindings(collection, CoreType::Enumerable.identity)
        return bindings if bindings.is_a?(Unknown)

        bindings.find(&.name.==("T")).try(&.value) ||
          Unknown.new(:no_annotation, "#{collection} does not state its element type")
      end

      private def scope_in(frame : Frame) : Scope
        scope = Scope.of(frame.context)
        return scope if frame.locals.empty?

        bindings = frame.locals.select(&.name.starts_with?("typeof(")).reverse!
        bindings.empty? ? scope : scope.copy_with(bindings: bindings)
      end

      private def constructed(
        call : Crystal::Call,
        evident : Syntax::Type,
        frame : Frame,
      ) : Resolution
        written = @types.resolve(evident, scope_in(frame))
        return written unless Syntax::WellKnown::New.named?(call.name)

        found = result_of(call, frame)
        return found unless found.is_a?(Unknown)
        return found if written.is_a?(TypeRef) && written.is?(:tuple)

        found.reason.unresolved_name? || found.reason.free_variable? ? written : found
      end

      private def typed(
        node : Crystal::ASTNode,
        frame : Frame,
      ) : Resolution
        return constant(node, frame.context, frame.visiting) if node.is_a?(Crystal::Path)
        if node.is_a?(Crystal::HashLiteral)
          name = node.name
          return named_hash(node, name, frame) if name && !name.is_a?(Crystal::Generic)
        end

        evident = Index::Evident.type(node)
        if evident.is_a?(Syntax::Type)
          return constructed(node, evident, frame) if node.is_a?(Crystal::Call)
          return @types.resolve(evident, scope_in(frame))
        end

        case node
        in Crystal::Var then variable(node.name, frame)
        in Crystal::InstanceVar, Crystal::ClassVar
          instance_var_types.of(node.name, frame.context, frame.visiting)
        in Crystal::Call                then result_of(node, frame)
        in Crystal::Path                then constant(node, frame.context, frame.visiting)
        in Crystal::ImplicitObj         then case_subject(node, frame)
        in Crystal::If, Crystal::Unless then branch_value(node, frame)
        in Crystal::Return, Crystal::Break, Crystal::Next
          TypeRef.of(:no_return)
        in Crystal::Case   then case_value(node, frame)
        in Crystal::Select then select_value(node, frame)
        in Crystal::While, Crystal::Until
          while_value(Repeated.of(node, Array(Crystal::ASTNode).new), frame)
        in Crystal::ExceptionHandler then rescued_value(node, frame)
        in Crystal::Assign           then assigned_value(node, frame)
        in Crystal::OpAssign         then op_assigned(node, frame)
        in Crystal::Yield            then yielded_result(frame.context)
        in Crystal::SizeOf, Crystal::InstanceSizeOf, Crystal::AlignOf, Crystal::InstanceAlignOf
          TypeRef.of(:int32)
        in Crystal::RangeLiteral      then range_value(node, frame)
        in Crystal::Or                then or_value(node, frame)
        in Crystal::And               then and_value(node, frame)
        in Crystal::ArrayLiteral      then array_value(node, frame)
        in Crystal::HashLiteral       then hash_literal(node, frame)
        in Crystal::TupleLiteral      then tuple_value(node, frame)
        in Crystal::NamedTupleLiteral then named_tuple_value(node, frame)
        in Crystal::Nop               then TypeRef.of(:nil)
        in Crystal::Splat, Crystal::DoubleSplat
          Unknown.new(:splatted, "`#{node}` spreads an unknown number of values")
        in Crystal::ProcLiteral then proc_value(node, frame)
        in Crystal::TypeOf      then typeof_value(node, frame)
        in Crystal::Expressions then expressions_value(node, frame)
        in Crystal::Global      then special_variable(node)
        in Crystal::ASTNode
          Unknown.new(:inference_needed, "the type of `#{node}` is not written in the source")
        end
      end

      private def special_variable(node : Crystal::Global) : Resolution
        type = Builtins.special_variable(node.name)
        return @types.resolve(type, Scope::TOP) if type

        Unknown.new(:unresolved_name, node.name)
      end

      private def variable(
        name : String,
        frame : Frame,
      ) : Resolution
        return narrowed_self(name, frame) if Syntax::WellKnown::SelfName.named?(name)
        facts = facts_for(frame.context)
        if (assigner = macro_expansions.assigning(name, frame.context, facts))
          detail = "`#{name}` is assigned by the expansion of `#{assigner}`, " \
                   "which flow does not follow"
          return Unknown.new(:macro, detail)
        end
        key = variable_key(name, frame.context)
        exits = exits_for(frame.context, frame.visiting + [key])
        if (local = local_bound(name, frame))
          return narrow(local.value, name, steps_since(local, frame, exits, facts), frame)
        end
        steps = Flow.steps(name, frame.context.ancestors, exits, facts)
        return key.cycle if frame.visiting.includes?(key)

        if (shared = closured(name, key, frame))
          return shared
        end
        if (captured = captured(name, frame))
          return captured
        end

        if (inner = shadowing_block(name, frame.context))
          from_block = block_parameter(name, frame.visited(key))
          if from_block
            inner_steps = Flow.steps(name, frame.context.ancestors[inner..], exits, facts)
            return narrow(from_block, name, inner_steps, frame)
          end
        end
        if (enclosing = enclosing_rescue(name, frame.context))
          handler, rescued = enclosing
          inner_steps = Flow.steps(name, frame.context.ancestors[handler..], exits, facts)
          bound = rescued_type(rescued, frame.context)
          return narrow(bound, name, inner_steps, frame)
        end

        base = declared_variable(name, frame, steps)
        narrow(base, name, steps, frame)
      end

      private def narrowed_self(name : String, frame : Frame) : Resolution
        this = implicit_self(frame.context)
        return this unless frame.context.def_node

        exits = exits_for(frame.context, frame.visiting)
        narrow(this, name, Flow.steps(name, frame.context.ancestors, exits), frame)
      end

      private def local_bound(name : String, frame : Frame) : Binding?
        named = frame.locals.select(&.name.==(name))
        placed = named.max_by? { |local| local.position(frame.context.ancestors) || -1 }
        return placed if placed && placed.position(frame.context.ancestors)

        named.last?
      end

      private def steps_since(
        local : Binding,
        frame : Frame,
        exits : Terminator,
        facts : BodyFacts?,
      ) : Array(Flow::Step)
        ancestors = frame.context.ancestors
        position = local.position(ancestors)
        steps = Flow.steps(local.name, ancestors, exits, facts, position || 0)
        steps.reject do |step|
          step.is_a?(Flow::Looped) && step.read.head? &&
            (position.nil? || local.heads?(step.loop.node))
        end
      end

      private def assigned_value(name : String, context : Syntax::Context) : Resolution?
        ancestors = context.ancestors
        return if ancestors.size < 2

        target = ancestors[-1]
        assign = ancestors[-2]
        return unless assign.is_a?(Crystal::Assign) && assign.target.same?(target)
        return unless target.is_a?(Crystal::Var) && target.name == name

        value = assign.value
        type_of(value, Frame.of(context.at(ancestors[0...-1] + [value])))
      end

      private def captured(
        name : String,
        frame : Frame,
      ) : Resolution?
        index = frame.context.proc_index
        definition = frame.context.def_node
        return unless index && definition
        return if definition.args.any?(&.name.==(name))
        return if shadowing_block(name, frame.context).try(&.> index)

        inner = facts_of(definition.body)
        declared = LocalDeclarations.find(frame.context.ancestors[index..], name)
        return unless inner.assigned(name).empty? && declared.is_a?(NotDeclared)
        return if inner.rescued(name)

        variable(name, frame.within(frame.context.outside_proc(index)))
      end

      private def closured(name : String, key : VariableVisit, frame : Frame) : Resolution?
        ancestors = frame.context.ancestors
        start = frame.context.scope_index
        method = start ? ancestors[start] : nil
        body = frame.context.scope_body
        return unless body && facts_of(body).nests?

        parameters = method.is_a?(Crystal::Def) ? method.args.map(&.name) : Array(String).new
        closures = @memos.closures[body.object_id] ||= Closures.of(body, parameters)
        prefix = start ? ancestors[0..start] : Array(Crystal::ASTNode).new
        entered = ancestors[prefix.size..].select do |node|
          node.is_a?(Crystal::Block) || node.is_a?(Crystal::ProcLiteral)
        end
        shared = closures.variable(name, entered)
        return unless shared

        typing = VariableVisit.new(name, shared.object_id)
        return typing.cycle if frame.visiting.includes?(typing)

        inner = frame.visited(key).visited(typing)
        captured = shared.sites.any? do |site|
          shared.reassigned_around?(site) && captured_at?(site, prefix, inner)
        end
        every_value(name, shared, prefix, inner) if captured
      end

      private def captured_at?(
        site : Closures::Site,
        prefix : Array(Crystal::ASTNode),
        frame : Frame,
      ) : Bool
        return true if site.node.is_a?(Crystal::ProcLiteral)

        call = site.path[-2]?
        return false unless call.is_a?(Crystal::Call)
        return false if @workspace.named(call.name).none?(&.captures_block)

        outer = frame.within(frame.context.within(prefix + site.path[0...-1]))
        outer = frame.within(outside(call, outer.context))
        receiver = of_call(call, outer)
        return false if receiver.is_a?(Unknown)

        @methods.dispatch(receiver, shape_of(call, outer)).any?(&.captures_block)
      end

      private def every_value(
        name : String,
        shared : Closures::Variable,
        prefix : Array(Crystal::ASTNode),
        frame : Frame,
      ) : Resolution
        declared = from_declaration(name, frame.context)
        return declared if declared

        values = Array(Resolution).new(shared.assignments.size + 1)
        if shared.parameter?
          context = shared.scopes.empty? ? frame.context.within(prefix) : frame.context
          given = from_parameter(name, context.def_node, context) || block_parameter(name, frame)
          values << given if given
        end
        values << TypeRef.of(:nil) if read_unset?(name, shared, prefix, frame)
        deferred = Array(Closures::Assignment).new
        shared.assignments.each do |assignment|
          typed = type_of(assignment.value, assigned_at(assignment, prefix, frame))
          if typed.is_a?(Unknown) && typed.reason.cycle?
            deferred << assignment
          else
            values << typed
          end
        end
        seed = @unions.union(values)
        return seed if deferred.empty? || seed.is_a?(Unknown)

        widened(name, seed, deferred, prefix, frame)
      end

      private def widened(
        name : String,
        seed : Resolution,
        assignments : Array(Closures::Assignment),
        prefix : Array(Crystal::ASTNode),
        frame : Frame,
      ) : Resolution
        current = seed
        WIDENING_PASSES.times do
          seeded_frame = frame.with_locals(seeded(frame.locals, name, current))
          values = [current] of Resolution
          assignments.each do |assignment|
            values << type_of(assignment.value, assigned_at(assignment, prefix, seeded_frame))
          end
          grown = @unions.union(values)
          return grown if grown.is_a?(Unknown) || grown == current

          current = grown
        end
        Unknown.new(:cycle, "#{name} widens every time it is assigned, so declare its type")
      end

      private def read_unset?(
        name : String,
        shared : Closures::Variable,
        prefix : Array(Crystal::ASTNode),
        frame : Frame,
      ) : Bool
        return false if shared.always_assigned?

        unset = TypeRef.of(:nil)
        shared.reads.any? do |path|
          context = frame.context.within(prefix + path)
          exits = exits_for(context, frame.visiting)
          steps = Flow.steps(name, context.ancestors, exits, facts_for(context))
          assigning = steps.select { |step| Narrowing.assigning?(step) }
          left = narrow(unset, name, assigning, frame.within(context))
          UnionRef.members_of(left).includes?(unset)
        end
      end

      private def assigned_at(
        assignment : Closures::Assignment,
        prefix : Array(Crystal::ASTNode),
        frame : Frame,
      ) : Frame
        frame.within(frame.context.within(prefix + assignment.path))
      end

      private def facts_of(body : Crystal::ASTNode) : BodyFacts
        @memos.facts[body.object_id] ||= BodyFacts.of(body)
      end

      private def facts_for(context : Syntax::Context) : BodyFacts?
        definition = context.def_node
        body = definition ? definition.body : context.scope_body
        return unless body

        branches = MacroBranch.within_scope(context)
        innermost = branches.last?
        return facts_of(body) unless innermost

        @memos.facts[innermost.parsed.object_id] ||= BodyFacts.of(body, branches)
      end

      private def shadowing_block(name : String, context : Syntax::Context) : Int32?
        nodes = context.ancestors
        index = nodes.rindex do |node|
          case node
          when Crystal::Block       then node.args.any?(&.name.==(name))
          when Crystal::ProcLiteral then node.def.args.any?(&.name.==(name))
          else                           false
          end
        end
        index if index && nodes[index].is_a?(Crystal::Block)
      end

      private def narrow(
        base : Resolution,
        name : String,
        steps : Array(Flow::Step),
        frame : Frame,
      ) : Resolution
        steps.reduce(base) do |current, step|
          case step
          in Flow::Assigned
            narrow_assigned(current, step, name, frame)
          in Flow::Branched
            branched(current, step, name, frame)
          in Flow::Reassigned
            narrow_reassigned(current, step, name, frame)
          in Flow::Looped
            looped(current, step, name, frame)
          in Flow::OrAssigned
            narrow_or_assigned(current, step, name, frame)
          in Flow::AndAssigned
            value = compounded(current, step, name, frame)
            @unions.union([@narrowing.falsey(current), value] of Resolution)
          in Flow::Merged
            merged(current, step, name, frame)
          in Flow::Truthy, Flow::IsA, Flow::RespondsTo
            @narrowing.apply(current, step, frame.context)
          in Flow::Declared
            declared_step(step, name, frame)
          end
        end
      end

      private def variable_key(name : String, context : Syntax::Context) : VariableVisit
        owner = context.blocks.last? || context.def_node
        VariableVisit.new(name, owner.try(&.object_id))
      end

      private def declared_variable(
        name : String,
        frame : Frame,
        steps : Array(Flow::Step),
      ) : Resolution
        definition = frame.context.def_node
        facts = facts_for(frame.context)
        unless facts
          return Unknown.new(:no_annotation, "#{name} is outside any method or script")
        end

        rescued = facts.rescued(name)
        from_active_rescue(rescued, frame.context) ||
          from_parameter(name, definition, frame.context) ||
          from_block_arg(name, definition, frame.context) ||
          from_declaration(name, frame.context) ||
          from_block_parameter(name, frame) ||
          from_rescue(rescued, frame.context) ||
          from_assignments(name, facts, frame, steps)
      end

      private def branched(
        current : Resolution,
        step : Flow::Branched,
        name : String,
        frame : Frame,
      ) : Resolution
        return current if !step.assigns && (current.is_a?(TypeVar) || current.is_a?(Unknown))

        exits = exits_for(frame.context, frame.visiting)
        results = Array(Resolution).new(step.branches.size)
        step.branches.each do |branch|
          body = branch.body
          entry = Flow.new(name, exits, facts_for(frame.context))
          next if body && entry.exits?(body, step.within)

          entry.collect(step.cond, branch.positive, step.within)
          start = narrow(current, name, entry.steps, frame)
          if body && !body.is_a?(Crystal::Nop)
            inner = Flow.new(name, exits, facts_for(frame.context))
            inner.walk(body, step.within + [body])
            start = narrow(start, name, inner.steps, frame)
          end
          results << start
        end
        return TypeRef.of(:no_return) if results.empty?

        @unions.union(results)
      end

      private def value_type(value : Crystal::ASTNode, locals : Array(Binding)) : Resolution?
        return unless locals.empty?

        @memos.typed_values[value.object_id]?.try(&.result)
      end

      private def remember_value(
        value : Crystal::ASTNode,
        typed : Resolution,
        locals : Array(Binding),
      ) : Resolution
        if locals.empty? && !unsettled?(typed)
          @memos.typed_values[value.object_id] = TypedValue.new(value, typed)
        end
        typed
      end

      private def constructed_result(
        call : Crystal::Call,
        context : Syntax::Context,
        visiting : Array(Visit),
      ) : Resolution
        key = ConstructionKey.new(CallKey.of(call, context), visiting)
        cached = @memos.constructions[key]?
        return cached.result if cached && cached.context.same_as?(context)

        exhausted = @depth_exhausted
        result = computed_result(call, Frame.new(context, Array(Binding).new, visiting))
        if exhausted == @depth_exhausted && !unsettled?(result)
          stored = ConstructionKey.new(key.call, visiting.dup)
          @memos.constructions[stored] = CachedCall.new(call, context, result)
        end
        result
      end

      private def unsettled?(typed : Resolution) : Bool
        typed.is_a?(Unknown) && (typed.reason.cycle? || typed.reason.too_deep?)
      end

      private def seeded(
        locals : Array(Binding),
        name : String,
        seed : Resolution,
        anchor : Binding::Anchor = Binding::Unanchored.new,
      ) : Array(Binding)
        kept = locals.reject do |local|
          local.name == name && (!local.anchor.is_a?(Binding::AtLoop) || local.anchor == anchor)
        end
        kept << Binding.new(name, seed, anchor)
      end

      private def elements(
        nodes : Array(Crystal::ASTNode),
        frame : Frame,
        & : Resolution -> Resolution
      ) : Resolution
        if nodes.empty?
          return Unknown.new(:no_annotation, "an empty literal needs `of T` to state its type")
        end

        typed = Array(Resolution).new(nodes.size)
        nodes.each { |element| typed << literal_element(element, frame) }
        inner = @unions.union(typed)
        return inner if inner.is_a?(Unknown)

        yield inner
      end

      private def literal_element(node : Crystal::ASTNode, frame : Frame) : Resolution
        return type_of(node, frame) unless node.is_a?(Crystal::Splat)

        spread = type_of(node.exp, frame)
        @unions.union(UnionRef.members_of(spread).map { |member| spread_element(member) })
      end

      private def spread_element(collection : Resolution) : Resolution
        case collection
        in Unknown then collection
        in TypeRef
          return @unions.union(collection.arguments) if collection.fixed_tuple?

          element_of(collection)
        in UnionRef, MetaRef, TypeVar, ProgramRef
          Unknown.new(:no_annotation, "#{collection} does not state its element type")
        end
      end

      private def same_block(
        assignments : Array(Crystal::ASTNode),
        placed : Array(Reassignment),
        context : Syntax::Context,
      ) : Array(Crystal::ASTNode)
        block_call = context.blocks.last?
        return assignments unless block_call

        kept = assignments.select do |value|
          item = placed.find(&.value.same?(value))
          item.nil? || item.path.none?(Crystal::Block) || item.path.any?(&.same?(block_call))
        end
        kept.empty? ? assignments : kept
      end

      private def enclosing_rescue(
        name : String,
        context : Syntax::Context,
      ) : {Int32, Crystal::Rescue}?
        (context.ancestors.size - 1).downto(0) do |index|
          node = context.ancestors[index]
          return {index, node} if node.is_a?(Crystal::Rescue) && node.name == name
        end
      end

      private def rescued_type(rescued : Crystal::Rescue, context : Syntax::Context) : Resolution
        types = rescued.types
        return TypeRef.of(:exception) unless types

        scope = Scope.of(context)
        @unions.union(types.map { |type| @types.resolve(Syntax::TypeReader.read(type), scope) })
      end

      private def outside(call : Crystal::Call, context : Syntax::Context) : Syntax::Context
        enclosing_blocks = context.blocks[0...context.blocks.index!(call)]
        upto = context.ancestors.index(&.same?(call))
        outer_ancestors = upto ? context.ancestors[0..upto] : context.ancestors
        Syntax::Context.new(
          context.enclosing,
          context.type_vars,
          context.def_node,
          enclosing_blocks,
          outer_ancestors,
          context.path,
          context.instance,
        )
      end

      private def implicit_receiver(call : Crystal::Call, context : Syntax::Context) : Resolution
        scope = yield_scope(context)
        return implicit_target(call, context) if scope.is_a?(Unscoped) || scope.is_a?(Unknown)

        defs = @methods.named_on(scope, call.name, context.path)
        defs.empty? ? implicit_target(call, context) : scope
      end

      private def implicit_target(call : Crystal::Call, context : Syntax::Context) : Resolution
        this = implicit_self(context)
        return this unless this.is_a?(TypeRef)

        below = @methods.answered_below(this, call.name, context.path)
        return @unions.union(below) unless below.empty?
        return this unless @methods.extends_itself?(this.identity)
        return this unless @methods.named_on(this, call.name, context.path).empty?

        metaclass = MetaRef.new(this)
        @methods.named_on(metaclass, call.name, context.path).empty? ? this : metaclass
      end

      private def opaque_block?(block_call : Crystal::Call) : Bool
        Index::MacroCall.like?(block_call, @workspace)
      end

      private def block_scope(
        block_call : Crystal::Call,
        context : Syntax::Context,
      ) : Resolution | Unscoped
        outer = outside(block_call, context)
        target = of_call(block_call, outer)
        return target if target.is_a?(Unknown)

        shape = shape_of(block_call, outer)
        defs = @methods.dispatch(target, shape)
        if defs.empty?
          return @methods.missing(block_call.name, target)
        end

        scoped = defs.select(&.with_yield)
        return Unscoped.new if scoped.empty?

        @unions.union(scoped.map { |entry| with_scope(entry, target, shape.types) })
      end

      private def with_scope(
        entry : Index::Def,
        receiver : Resolved,
        arguments : Array(Resolution),
      ) : Resolution
        definition = entry.node
        unless definition
          return Unknown.new(:no_annotation, "#{entry.qualified} yields with an unknown scope")
        end

        owner = entry.owner
        enclosing = owner.is_a?(Index::Identity) ? [owner] : Array(Index::Identity).new
        sites = Syntax::YieldSites.in(
          definition, enclosing, entry.free_vars, entry.path, @workspace.crystal_version
        )
        visiting = Array(Visit){DefVisit.of(entry)}
        scopes = Array(Resolution).new
        sites.each do |site|
          expression = site.node.scope
          next unless expression

          if expression.is_a?(Crystal::Var) && Syntax::WellKnown::SelfName.named?(expression.name)
            scopes << owning(entry, receiver)
          else
            scopes << type_of(expression, site.context, visiting, Array(Binding).new)
          end
        end
        if scopes.empty?
          return Unknown.new(:no_annotation, "#{entry.qualified} yields without a scope")
        end

        scope = return_scope(entry, receiver, arguments, Site::NONE)
        scope.is_a?(Unknown) ? @unions.union(scopes) : @unions.rebind(@unions.union(scopes), scope)
      end

      private def loop_result(block : Crystal::Block, site : Site) : Resolution
        @unions.union(escape_values(Escapes.in(block).breaks, block, site.frame))
      end

      private def while_value(loop : Repeated, frame : Frame) : Resolution
        values = escape_values(Escapes.from(loop.body).breaks, loop.node, frame)
        values << TypeRef.of(:nil) unless loop.test.is_a?(Endless)
        @unions.union(values)
      end

      private def break_values(
        call : Crystal::Call,
        block : Crystal::Block,
        site : Site,
      ) : Array(Resolution)
        breaks = Escapes.in(block).breaks
        return Array(Resolution).new if breaks.empty?

        owned = site.frame.within(site.context.entering([call] of Crystal::ASTNode))
        escape_values(breaks, block, owned)
      end

      private def escape_values(
        found : Array(Escapes::Found),
        left : Crystal::ASTNode,
        frame : Frame,
      ) : Array(Resolution)
        found.map do |escape|
          exp = escape.node.exp
          next TypeRef.of(:nil).as(Resolution) unless exp

          path = [left] of Crystal::ASTNode
          path.concat(escape.ancestors) << escape.node << exp
          type_of(exp, frame.within(frame.context.entering(path)))
        end
      end

      private def implicit_self(context : Syntax::Context) : Resolution
        owner = context.owner
        return ProgramRef.new if owner.is_a?(Index::TopLevel)

        misplaced = @types.misplaced(owner, context.path) || wrapped_self(context)
        return misplaced if misplaced

        this = TypeRef.new(owner, Array(Resolution).new)
        index = context.proc_index
        return implicit_self(context.outside_proc(index)) if index

        definition = context.def_node
        return (context.instance_code? ? this : MetaRef.new(this)) unless definition

        definition.receiver ? MetaRef.new(this) : this
      end

      private def wrapped_self(context : Syntax::Context) : Unknown?
        wrapping = context.declaring_blocks.find do |call|
          !Index::RecordHead.of(call) && @workspace.wraps_block?(call.name)
        end
        return unless wrapping

        Unknown.new(:macro, "`#{wrapping.name}` puts this block inside another type")
      end

      private def enum_base(receiver : TypeRef) : Resolution
        namespace = @workspace.namespaces(receiver.identity).find(&.is_a?(Index::EnumNamespace))
        base = namespace.is_a?(Index::EnumNamespace) ? namespace.base_type : nil
        return TypeRef.of(:int32) unless namespace && base.is_a?(Syntax::Type)

        @types.resolve_lexically(base, Scope.of(receiver.identity.parent, namespace.path))
      end

      private def each_result(receiver : Resolved) : Resolution
        dispatch.result(receiver, Methods::CallShape.of_types("each", Array(Resolution).new, true))
      end

      private def stepped(start : Resolution?, by : Resolution?) : Resolution?
        return if !start.is_a?(TypeRef) || start.is?(:nil)

        integer = TypeRef.new(Index::Public.new("Int"), Array(Resolution).new)
        kept = by.nil? || by == start || (by.is_a?(TypeRef) && @unions.covers?(integer, by))
        TypeRef.new(Index::Public.new("Iterator"), [start] of Resolution) if kept
      end

      private def stepped_by(start : Resolved, by : Resolution) : Resolution
        return by if by.is_a?(Unknown)

        offset = arithmetic(by, "-", [by] of Resolution)
        element = arithmetic(start, "+", [offset])
        return element if element.is_a?(Unknown)

        TypeRef.new(Index::Public.new("Iterator"), [element] of Resolution)
      end

      private def clamped(receiver : Resolved, arguments : Array(Resolution)) : Resolution?
        range = arguments[0]? if arguments.size == 1
        bounds = range.is_a?(TypeRef) && range.is?(:range) ? range.arguments : arguments
        return unless bounds.size == 2

        @unions.union(bounds.map { |bound| without_nil(bound) } << receiver)
      end

      private def without_nil(type : Resolution) : Resolution
        @unions.union(UnionRef.members_of(type).reject do |member|
          member.is_a?(TypeRef) && member.is?(:nil)
        end)
      end

      private def rejected(receiver : Resolved, arguments : Array(Resolution)) : Resolution?
        type = arguments[0]?
        target = type.of if type.is_a?(MetaRef)
        return unless receiver.is_a?(TypeRef) && target.is_a?(TypeRef)

        element = element_of(receiver)
        return element if element.is_a?(Unknown)

        kept = UnionRef.members_of(element).reject do |member|
          member.is_a?(TypeRef) && @unions.containment(target, member).inside?
        end
        TypeRef.of(:array, [@unions.union(kept)] of Resolution)
      end

      private def compacted(receiver : TypeRef, collection : CoreType) : Resolution
        arguments = @types.arguments_as(collection.identity, receiver)
        value = arguments.last?
        return TypeRef.of(collection) unless value

        TypeRef.of(collection, arguments[0...-1] << without_nil(value))
      end

      private def flattened(receiver : TypeRef) : Resolution
        element = flat_element(receiver)
        return element if element.is_a?(Unknown)

        TypeRef.of(:array, [element] of Resolution)
      end

      private def flat_element(type : TypeRef) : Resolution
        element = type.arguments[0]?
        return Unknown.new(:no_annotation, "#{type} does not state its element type") unless element

        members = UnionRef.members_of(element).map do |member|
          next member unless member.is_a?(TypeRef)
          next flat_element(member) if member.is?(:array)
          next member unless flattens?(member)

          Unknown.new(:unsupported, "flatten over #{member}").as(Resolution)
        end
        @unions.union(members)
      end

      private def flattens?(member : TypeRef) : Bool
        return true if @workspace.module?(member.identity)

        chain = @types.ancestors(member.identity)
        return true if chain.is_a?(Unknown)

        chain.includes?(CoreType::Array.identity) || chain.includes?(Index::Public.new("Iterator"))
      end

      private def forwarded(
        entry : Index::Def,
        target : Crystal::ASTNode,
        arguments : Array(Resolution),
        site : Site,
      ) : Resolution
        owner = entry.owner
        enclosing = owner.is_a?(Index::Identity) ? [owner] : Array(Index::Identity).new
        context = Syntax::Context.new(enclosing, Array(String).new, nil, entry.path, true)
        visit = DefVisit.of(entry)
        return visit.cycle if site.visiting.includes?(visit)

        visiting = site.visiting + [visit]
        delegate = type_of(target, context, visiting, Array(Binding).new)
        return delegate if delegate.is_a?(Unknown)

        shape = Methods::CallShape.of_types(entry.name, arguments, !site.block.nil?)
        dispatch.result(delegate, shape, Site.new(site.block, site.frame.with_visiting(visiting)))
      end

      private def return_scope(
        entry : Index::Def,
        receiver : Resolved,
        arguments : Array(Resolution),
        site : Site,
      ) : Scope | Unknown
        scope = owner_scope(entry, receiver)
        return scope if scope.is_a?(Unknown)

        owner = entry.owner
        bindings = scope.bindings
        free_vars = entry.free_vars.dup
        if receiver.is_a?(MetaRef) && owner.is_a?(Index::Identity)
          owner_vars = @types.type_vars_of(owner)
          free_vars.concat(owner_vars.reject { |name| bindings.any?(&.name.==(name)) })
        end
        bind_arguments(entry, arguments, free_vars, bindings, scope)
        bind_parameter_types(entry, arguments, site.named, bindings, scope)
        bind_named(entry, site.named, free_vars, bindings, scope)
        bind_block(entry, site, free_vars, bindings, scope)
        entry.free_vars.each do |free_var|
          next if bindings.any?(&.name.==(free_var))

          bindings << Binding.new(
            free_var,
            Unknown.new(
              :free_variable,
              "#{free_var} is not fixed by the arguments or block of #{entry.qualified}",
            ),
          )
        end
        scope
      end

      private def owner_scope(entry : Index::Def, receiver : Resolved) : Scope | Unknown
        owner = entry.owner
        if owner.is_a?(Index::TopLevel)
          return Scope.new(owner, entry.free_vars, Array(Binding).new, entry.path)
        end

        instance = receiver.is_a?(MetaRef) ? receiver.of : receiver
        owner_vars = @types.type_vars_of(owner)
        bindings = Array(Binding).new
        if instance.is_a?(TypeRef)
          inherited = @types.bindings(instance, owner)
          case inherited
          in Array(Binding) then bindings.concat(inherited)
          in Unknown
            return inherited unless receiver.is_a?(MetaRef) && owner_vars.empty?
          end
        end
        shimmed = entry.receiver.instance? && !@shims.find(entry).nil?
        bindings << Binding.new("self", shimmed ? receiver : instance)
        Scope.new(owner, owner_vars + entry.free_vars, bindings, entry.path)
      end

      private def constant(
        path : Crystal::Path,
        context : Syntax::Context,
        visiting : Array(Visit),
      ) : Resolution
        scope = Scope.of(context)
        if path.names.size == 1 && !path.global? && scope.type_vars.includes?(path.names[0])
          return MetaRef.new(TypeVar.new(path.names[0]))
        end
        named = Syntax::Named.new(path.names, path.global?)
        if (builtin = Builtins.constant_type(path.names.join("::")))
          return @types.resolve(builtin, Scope::TOP)
        end
        located = @types.locate_any(named, scope)
        if located.is_a?(Unknown)
          inherited = @types.resolve(named, scope)
          return inherited.is_a?(Unknown) ? located : @unions.metaclass_of(inherited)
        end

        declared = @workspace.constants(located)
        if declared.empty? || @workspace.declared_apart?(located, context.path)
          return @unions.metaclass_of(@types.resolve(named, scope))
        end
        constants = declared.reject { |entry| @workspace.wrapped?(entry) }
        misplaced = @types.misplaced(located, context.path)
        return misplaced if misplaced && constants.empty?

        visit = ConstantVisit.new(located)
        return visit.cycle if visiting.includes?(visit)

        @unions.union(constants.map { |entry| constant_type(entry, visiting + [visit]) })
      end

      private def placeholder?(expression : Crystal::ASTNode) : Bool
        expression.is_a?(Crystal::Call) && expression.obj.nil? && expression.name == "uninitialized"
      end

      private def constant_type(entry : Index::Constant, visiting : Array(Visit)) : Resolution
        owner = entry.identity.parent
        if owner.is_a?(Index::Identity) && @workspace.enum?(owner)
          return TypeRef.new(owner, Array(Resolution).new)
        end
        owner_scope = Scope.of(owner, entry.path)
        expression = entry.expression
        enclosing = owner.is_a?(Index::Identity) ? [owner] : Array(Index::Identity).new
        context = Syntax::Context.new(enclosing, Array(String).new, nil, entry.path)
        if expression.is_a?(Crystal::Path)
          return type_of(expression, context, visiting, Array(Binding).new)
        end

        type = entry.type
        if type.is_a?(Syntax::Type)
          evident = @types.resolve(type, owner_scope)
          return evident unless expression && @types.unapplied_generic?(evident)

          applied = type_of(expression, context, visiting, Array(Binding).new)
          return applied.is_a?(Unknown) ? evident : applied
        end
        unless expression
          return Unknown.new(:no_annotation, "#{entry.name} has no value to type")
        end
        if Index::MacroTarget.generated?(entry.path) && placeholder?(expression)
          detail = "#{entry.name} is set by a macro whose value the helper did not export"
          return Unknown.new(:macro, detail)
        end

        type_of(expression, context, visiting, Array(Binding).new)
      end

      private def block_parameter(
        name : String,
        frame : Frame,
      ) : Resolution?
        frame.context.blocks.reverse_each do |call|
          block = call.block
          next unless block
          introduced = BlockInputs.introduced(block, name)
          case introduced
          in BlockInputs::NotIntroduced
            next
          in BlockInputs::Parameter
            index = introduced.index
            unpacked = nil
          in BlockInputs::Unpacked
            index = introduced.parameter_index
            unpacked = introduced
          end

          collected = BlockInputs.collected(block, index, name)
          return collected if collected

          outer = outside(call, frame.context)
          receiver = of_call(call, frame.within(outer))
          return receiver if receiver.is_a?(Unknown)

          input = block_inputs.remembered(call, index) || begin
            around = frame.within(outer)
            shape = shape_of(call, around)
            site = Site.new(block, around, shape.named)
            given = block_inputs.of(receiver, shape, index, block.args.size, site)
            computed = without_foreign_vars(given, outer)
            if frame.locals.empty? && !unsettled?(computed)
              block_inputs.remember(call, index, computed)
            end
            computed
          end
          return input unless unpacked

          return block_inputs.unpacked_element(input, unpacked.path, name)
        end
        nil
      end

      private def bind_block(
        entry : Index::Def,
        site : Site,
        free_vars : Array(String),
        bindings : Array(Binding),
        scope : Scope,
      ) : Nil
        restriction = block_inputs.restriction_of(entry)
        return unless restriction
        output = restriction.output
        return unless output

        block = site.block
        unless block
          passed = site.block_arg
          return unless passed

          result = passed_block_result(passed, site, scope, restriction)
          Unify.bind(output, result, free_vars, bindings, @types, scope)
          return
        end

        result = block_result(restriction, block, site, scope)
        Unify.bind(output, result, free_vars, bindings, @types, scope)
        return unless block_inputs.shimmed?(entry)

        widen_memo(output, restriction, block, site, bindings, scope)
      end

      private def widen_memo(
        output : Syntax::Type,
        restriction : Syntax::Proc,
        block : Crystal::Block,
        site : Site,
        bindings : Array(Binding),
        scope : Scope,
      ) : Nil
        return unless output.is_a?(Syntax::Named) && output.names.size == 1

        name = output.names[0]
        index = bindings.index(&.name.==(name))
        return unless index

        MEMO_PASSES.times do
          known = bindings[index].value
          return if known.is_a?(Unknown)

          grown = @unions.union([known, block_result(restriction, block, site, scope)])
          return if grown == known

          bindings[index] = Binding.new(name, grown)
        end
        bindings[index] = Binding.new(
          name, Unknown.new(:too_deep, "#{name} grows with every pass of the block")
        )
      end

      private def block_result(
        restriction : Syntax::Proc,
        block : Crystal::Block,
        site : Site,
        scope : Scope,
      ) : Resolution
        resolved = restriction.inputs.map { |input| @types.resolve(input, scope) }
        inputs = block_inputs.splatted(resolved, block)
        locals = site.locals.dup
        anchor = Binding::AtLoop.new(block.object_id)
        block.args.each_with_index do |argument, index|
          input = BlockInputs.collected(block, index, argument.name) || inputs[index]?
          next unless input

          unpacked = block.unpacks.try(&.[index]?)
          next locals << Binding.new(argument.name, input, anchor) unless unpacked

          block_inputs.bind_unpacked(input, unpacked, locals, anchor)
        end
        body = block.body
        nexts = Escapes.in(block).nexts
        inner = site.frame.with_locals(locals)
        results = escape_values(nexts, block, inner)
        results << type_of(body, inner.inside(block, body))
        @unions.union(results)
      end

      private def passed_block_result(
        passed : Crystal::ASTNode,
        site : Site,
        scope : Scope,
        restriction : Syntax::Proc,
      ) : Resolution
        if passed.is_a?(Crystal::ProcPointer)
          return proc_pointer_result(passed, site, scope, restriction)
        end

        proc = type_of(passed, site.frame)
        return proc if proc.is_a?(Unknown)
        if proc.is_a?(TypeRef) && proc.is?(:proc) && (output = proc.arguments.last?)
          return output
        end

        Unknown.new(:no_annotation, "the passed block is a #{proc}, not a Proc with a signature")
      end

      private def proc_pointer_result(
        pointer : Crystal::ProcPointer,
        site : Site,
        scope : Scope,
        restriction : Syntax::Proc,
      ) : Resolution
        inputs = restriction.inputs.map { |input| @types.resolve(input, scope) }
        arguments = Array(Resolution).new(pointer.args.size)
        pointer.args.each_with_index do |argument, index|
          typed = Syntax::TypeReader.read(argument)
          arguments << if typed.is_a?(Syntax::Type)
            @types.resolve(typed, Scope.of(site.context))
          else
            inputs[index]? || Unknown.new(:unsupported, "proc pointer argument #{argument}")
          end
        end
        obj = pointer.obj
        receiver = if obj
                     type_of(obj, site.context, site.visiting, site.locals)
                   else
                     implicit_self(site.context)
                   end
        return receiver if receiver.is_a?(Unknown)

        shape = Methods::CallShape.of_types(pointer.name, arguments, false)
        dispatch.result(receiver, shape)
      end

      private def bind_arguments(
        entry : Index::Def,
        arguments : Array(Resolution),
        free_vars : Array(String),
        bindings : Array(Binding),
        scope : Scope,
      ) : Nil
        positional = entry.parameters.select(&.kind.positional?)
        positional.each_with_index do |parameter, index|
          restriction = parameter.restriction
          next unless restriction.is_a?(Syntax::Type)

          argument = arguments[index]? || defaulted(parameter, scope)
          next unless argument

          Unify.bind(restriction, argument, free_vars, bindings, @types, scope)
        end
        bind_splat(entry, positional.size, arguments, free_vars, bindings, scope)
      end

      private def bind_splat(
        entry : Index::Def,
        offset : Int32,
        arguments : Array(Resolution),
        free_vars : Array(String),
        bindings : Array(Binding),
        scope : Scope,
      ) : Nil
        restriction = entry.parameters.find(&.kind.splat?).try(&.restriction)
        return unless restriction.is_a?(Syntax::Type)

        given = packed(arguments, offset)
        if restriction.is_a?(Syntax::Splat)
          return Unify.bind(restriction.inner, given, free_vars, bindings, @types, scope)
        end
        first = given.is_a?(Unknown) ? given : arguments[offset]?
        Unify.bind(restriction, first, free_vars, bindings, @types, scope) if first
      end

      private def packed(arguments : Array(Resolution), offset : Int32) : Resolution
        spread = arguments.first(offset).find do |argument|
          argument.is_a?(Unknown) && argument.reason.splatted?
        end
        return spread if spread

        members = arguments.skip(offset)
        unknown = members.find(&.is_a?(Unknown))
        return unknown if unknown

        TypeRef.of(:tuple, members)
      end

      private def bind_parameter_types(
        entry : Index::Def,
        arguments : Array(Resolution),
        named : Array(Binding),
        bindings : Array(Binding),
        scope : Scope,
      ) : Nil
        entry.parameters.select(&.kind.positional?).each_with_index do |parameter, index|
          argument = arguments[index]?
          argument ||= named.find(&.name.==(parameter.external_name)).try(&.value)
          argument ||= defaulted(parameter, scope)
          bindings << Binding.new("typeof(#{parameter.name})", argument) if argument
        end
      end

      private def defaulted(parameter : Index::Parameter, scope : Scope) : Resolution?
        default_type = parameter.default_type
        default_type ? @types.resolve(default_type, scope) : nil
      end

      private def bind_named(
        entry : Index::Def,
        named : Array(Binding),
        free_vars : Array(String),
        bindings : Array(Binding),
        scope : Scope,
      ) : Nil
        options = entry.parameters.find(&.kind.double_splat?)
        named.each do |argument|
          parameter = entry.parameters.find(&.external_name.==(argument.name)) || options
          restriction = parameter.try(&.restriction)
          next unless restriction.is_a?(Syntax::Type)

          Unify.bind(restriction, argument.value, free_vars, bindings, @types, scope)
        end
      end

      private def enum_each(receiver : Resolved, scope : Scope) : Resolution?
        return unless receiver.is_a?(MetaRef)

        enum_type = receiver.of
        return unless enum_type.is_a?(TypeRef)

        namespace = @workspace.namespaces(enum_type.identity).find(&.is_a?(Index::EnumNamespace))
        flags = namespace.is_a?(Index::EnumNamespace) && namespace.flags
        members = @workspace.constants_of(enum_type.identity).reject do |constant|
          flags && constant.identity.last.in?("None", "All")
        end
        return TypeRef.of(:nil) if members.empty?

        scope.bound("U")
      end

      private def nil_asserted?(receiver : Resolved, arguments : Array(Resolution)) : Bool
        return false unless receiver.is_a?(TypeRef) && receiver.is?(:nil)

        expectation = arguments[0]?
        expectation.is_a?(TypeRef) && expectation.identity == BE_NIL_EXPECTATION
      end

      private def declared_step(
        step : Flow::Declared,
        name : String,
        frame : Frame,
      ) : Resolution
        declared = Syntax::TypeReader.read(step.restriction)
        restriction = @types.resolve(declared, Scope.of(frame.context))
        value = step.value
        return restriction unless value && restriction.is_a?(Resolved)

        key = variable_key(name, frame.context)
        typed = type_of(value, frame.at(step.within).visited(key))
        return restriction unless typed.is_a?(Resolved) && @methods.admits?(restriction, typed)

        typed
      end

      private def parent_call(
        call : Crystal::Call,
        shape : Methods::CallShape,
        definition : Crystal::Def,
      ) : Methods::CallShape
        given = call.has_parentheses? ? shape.given : definition.args.size
        Methods::CallShape.new(definition.name, given, shape.block?, shape.arguments, shape.named)
      end

      private def computed_result(
        call : Crystal::Call,
        frame : Frame,
      ) : Resolution
        return TypeRef.of(:bool) if Receiver.chained_comparison?(call)

        case macro_precedence(call, frame.context)
        in .macro?
          annotated = macro_expansions.inside_annotation(call, frame.context)
          return annotated || macro_expansions.expansion(call, frame)
        in .undecided?
          detail = "`#{call.name}` is a macro or a def depending on arguments not known here"
          return Unknown.new(:macro, detail)
        in .def?
        end

        receiver = of_call(call, frame)
        return receiver if receiver.is_a?(Unknown)
        if receiver.is_a?(TypeRef) && receiver.fixed_tuple?
          element = tuple_element_at(receiver, call)
          return element if element
        end
        if receiver.is_a?(TypeRef) && receiver.labelled?
          element = labelled_element_at(receiver, call)
          return element if element
        end

        shape = shape_of(call, frame)
        site = Site.new(
          call.block, frame, shape.named, call.block_arg, ClassReach.of(call.obj),
          Precision.of(call.obj)
        )
        if call.obj.nil? && Syntax::WellKnown::Super.named?(call.name)
          return super_result(call, receiver, shape, site)
        end

        outcome = dispatch.result(receiver, shape, site)
        if outcome.is_a?(Unknown) && outcome.reason.unresolved_name?
          if (action = select_action(call, frame.context))
            return dispatch.result(receiver, shape_of(action, frame), site)
          end
        end
        if outcome.is_a?(Unknown)
          return macro_expansions.result(call, frame, outcome, receiver, shape)
        end

        block = call.block
        return outcome if block.nil?

        escaped = break_values(call, block, site)
        escaped.empty? ? outcome : @unions.union([outcome] + escaped)
      end

      private def block_inputs : BlockInputs
        @block_inputs ||= BlockInputs.new(@types, @methods, @shims, @unions, @memos, self)
      end

      private def instance_var_types : InstanceVarTypes
        @instance_var_types ||= InstanceVarTypes.new(@workspace, @types, @methods, @unions, self)
      end

      private def macro_expansions : MacroExpansions
        @macro_expansions ||= MacroExpansions.new(@workspace, @methods, @memos, self)
      end

      private def assigned_value(node : Crystal::Assign, frame : Frame) : Resolution
        own = type_of(node.value, frame)
        return own unless own.is_a?(TypeRef) && LiteralTarget.autocastable?(node.value)

        target = node.target
        declared = case target
                   in Crystal::InstanceVar, Crystal::ClassVar
                     declared_instance_var(target.name, frame.context)
                   in Crystal::Var     then declared_local(target.name, frame.context)
                   in Crystal::ASTNode then NotDeclared.new
                   end
        declared.is_a?(NotDeclared) ? own : @literals.choose(own, [declared])
      end

      private def branch_value(
        node : Crystal::If | Crystal::Unless,
        frame : Frame,
      ) : Resolution
        branches = Array(Resolution).new(2)
        branches << type_of(node.then, frame.inside(node, node.then))
        branches << type_of(node.else, frame.inside(node, node.else))
        @unions.union(branches)
      end

      private def range_value(
        node : Crystal::RangeLiteral,
        frame : Frame,
      ) : Resolution
        bounds = Array(Resolution).new(2)
        bounds << type_of(node.from, frame)
        bounds << type_of(node.to, frame)
        bounds.find(&.is_a?(Unknown)) || TypeRef.of(:range, bounds)
      end

      private def or_value(
        node : Crystal::Or,
        frame : Frame,
      ) : Resolution
        left = type_of(node.left, frame.inside(node, node.left))
        right = type_of(node.right, frame.inside(node, node.right))
        @unions.union([@narrowing.truthy(left), right] of Resolution)
      end

      private def and_value(
        node : Crystal::And,
        frame : Frame,
      ) : Resolution
        left = type_of(node.left, frame.inside(node, node.left))
        right = type_of(node.right, frame.inside(node, node.right))
        @unions.union([@narrowing.falsey(left), right] of Resolution)
      end

      private def array_value(
        node : Crystal::ArrayLiteral,
        frame : Frame,
      ) : Resolution
        name = node.name
        return named_collection(node, name, frame) if name

        elements(node.elements, frame) do |inner|
          TypeRef.new(CoreType::Array.identity, [inner] of Resolution)
        end
      end

      private def tuple_value(
        node : Crystal::TupleLiteral,
        frame : Frame,
      ) : Resolution
        members = Array(Resolution).new(node.elements.size)
        node.elements.each do |element|
          next members << type_of(element, frame) unless element.is_a?(Crystal::Splat)

          spread = type_of(element.exp, frame)
          return spread if spread.is_a?(Unknown)
          return type_of(element, frame) unless spread.is_a?(TypeRef) && spread.fixed_tuple?

          members.concat(spread.arguments)
        end
        members.find(&.is_a?(Unknown)) || TypeRef.of(:tuple, members)
      end

      private def named_tuple_value(
        node : Crystal::NamedTupleLiteral,
        frame : Frame,
      ) : Resolution
        members = Array(Resolution).new(node.entries.size)
        node.entries.each { |entry| members << type_of(entry.value, frame) }
        unknown = members.find(&.is_a?(Unknown))
        unknown || TypeRef.new(CoreType::NamedTuple.identity, members, node.entries.map(&.key))
      end

      private def proc_value(node : Crystal::ProcLiteral, frame : Frame) : Resolution
        definition = node.def
        written = Array(Resolution).new(definition.args.size + 1)
        definition.args.each { |argument| written << proc_input(argument, frame) }
        unknown = written.find(&.is_a?(Unknown))
        return unknown if unknown

        unread = definition.return_type
        return Unknown.new(:unsupported, unread.to_s) if unread

        result = proc_result(node, frame)
        return result if result.is_a?(Unknown)

        TypeRef.of(:proc, written << result)
      end

      private def proc_input(argument : Crystal::Arg, frame : Frame) : Resolution
        restriction = argument.restriction
        return written_type(restriction, frame) if restriction

        Unknown.new(:no_annotation, "`#{argument.name}` has no type")
      end

      private def written_type(node : Crystal::ASTNode, frame : Frame) : Resolution
        type = Syntax::TypeReader.read(node)
        return @types.resolve(type, scope_in(frame)) if type.is_a?(Syntax::Type)

        Unknown.new(:unsupported, node.to_s)
      end

      private def proc_result(node : Crystal::ProcLiteral, frame : Frame) : Resolution
        definition = node.def
        visible = frame.locals.reject { |local| definition.args.any?(&.name.==(local.name)) }
        inner = frame.with_locals(visible)
        body = [definition.body] of Crystal::ASTNode
        results = Array(Resolution).new
        results << type_of(definition.body, inner.within(frame.context.inside_proc(node, body)))
        ProcReturns.in(definition).each do |returned|
          exp = returned.node.exp
          next results << TypeRef.of(:nil) unless exp

          path = returned.path + [exp]
          results << type_of(exp, inner.within(frame.context.inside_proc(node, path)))
        end
        @unions.union(results)
      end

      private def typeof_value(
        node : Crystal::TypeOf,
        frame : Frame,
      ) : Resolution
        members = Array(Resolution).new(node.expressions.size)
        node.expressions.each { |inner| members << type_of(inner, frame) }
        members.find(&.is_a?(Unknown)) || @unions.metaclass_of(@unions.union(members))
      end

      private def expressions_value(
        node : Crystal::Expressions,
        frame : Frame,
      ) : Resolution
        last = node.expressions.last?
        return TypeRef.of(:nil) unless last

        type_of(last, frame.inside(node, last))
      end

      private def narrow_assigned(
        current : Resolution,
        step : Flow::Assigned,
        name : String,
        frame : Frame,
      ) : Resolution
        key = variable_key(name, frame.context)
        bound = seeded(frame.locals, name, current, Binding.at_step(step.within))
        seeded_frame = frame.at(step.within).visited(key).with_locals(bound)
        typed = value_type(step.value, frame.locals) ||
                remember_value(step.value, type_of(step.value, seeded_frame), frame.locals)
        converted(step.value, name, typed, frame)
      end

      private def looped(
        current : Resolution,
        step : Flow::Looped,
        name : String,
        frame : Frame,
      ) : Resolution
        return typed_loop(current, step, name, frame) unless frame.locals.empty?

        key = LoopKey.new(name, step.loop.node.object_id, step.read)
        known = @memos.loops[key]?
        return known.result if known

        typed = typed_loop(current, step, name, frame)
        @memos.loops[key] = TypedValue.new(step.loop.node, typed) unless unsettled?(typed)
        typed
      end

      private def typed_loop(
        current : Resolution,
        step : Flow::Looped,
        name : String,
        frame : Frame,
      ) : Resolution
        loop = step.loop
        head = loop_head(current, loop, name, frame)
        return head if head.is_a?(Unknown) || step.read.head?

        inner = at_head(head, loop, name, frame)
        entered = entering(head, loop, name, inner)
        finished = @unions.union([current, finishing(entered, loop, name, inner)] of Resolution)
        escapes = Escapes.from(loop.body)
        broken = escaping(escapes.breaks, entered, loop, name, inner)
        test = loop.test
        left = case test
               in Tested
                 [tested(finished, test.cond, !test.positive, loop, name, inner)] of Resolution
               in Endless
                 escapes.breaks.empty? ? [finished] of Resolution : Array(Resolution).new
               in Yielded
                 [finished] + escaping(escapes.nexts, entered, loop, name, inner)
               end
        @unions.union(left + broken)
      end

      private def loop_head(
        current : Resolution,
        loop : Repeated,
        name : String,
        frame : Frame,
      ) : Resolution
        pass = LoopPasses::Key.new(name, loop.node.object_id, current, frame.locals)
        @loop_passes.fetch(pass) { widened_head(current, loop, name, frame) }
      end

      private def widened_head(
        current : Resolution,
        loop : Repeated,
        name : String,
        frame : Frame,
      ) : Resolution
        nexts = Escapes.from(loop.body).nexts
        head = current
        WIDENING_PASSES.times do
          return head if head.is_a?(Unknown)
          if @loop_passes.spent?
            @depth_exhausted += 1
            return Unknown.new(:too_deep, "#{name} depends on too many nested loops")
          end

          @loop_passes.spend
          inner = at_head(head, loop, name, frame)
          entered = entering(head, loop, name, inner)
          values = [head, finishing(entered, loop, name, inner)] of Resolution
          grown = @unions.union(values + escaping(nexts, entered, loop, name, inner))
          return head if grown == head

          head = grown
        end
        Unknown.new(:cycle, "#{name} widens every time it is assigned, so declare its type")
      end

      private def at_head(head : Resolution, loop : Repeated, name : String, frame : Frame) : Frame
        anchor = Binding::AtLoop.new(loop.node.object_id)
        bound = seeded(frame.locals, name, head, anchor)
        frame.visited(variable_key(name, frame.context)).with_locals(bound)
      end

      private def entering(
        head : Resolution,
        loop : Repeated,
        name : String,
        frame : Frame,
      ) : Resolution
        test = loop.test
        case test
        in Tested           then tested(head, test.cond, test.positive, loop, name, frame)
        in Endless, Yielded then head
        end
      end

      private def tested(
        current : Resolution,
        cond : Crystal::ASTNode,
        positive : Bool,
        loop : Repeated,
        name : String,
        frame : Frame,
      ) : Resolution
        flow = loop_flow(name, frame)
        flow.collect(cond, positive, loop.within)
        narrow(current, name, flow.steps, frame)
      end

      private def finishing(
        entered : Resolution,
        loop : Repeated,
        name : String,
        frame : Frame,
      ) : Resolution
        flow = loop_flow(name, frame)
        flow.walk(loop.body, loop.within + [loop.body])
        narrow(entered, name, flow.steps, frame)
      end

      private def escaping(
        escapes : Array(Escapes::Found),
        entered : Resolution,
        loop : Repeated,
        name : String,
        frame : Frame,
      ) : Array(Resolution)
        exits = exits_for(frame.context, frame.visiting)
        results = Array(Resolution).new(escapes.size)
        escapes.each do |escape|
          path = loop.within + escape.ancestors + [escape.node]
          steps = Flow.steps(name, path, exits, facts_for(frame.context), loop.within.size)
          results << narrow(entered, name, steps, frame)
        end
        results
      end

      private def loop_flow(name : String, frame : Frame) : Flow
        exits = exits_for(frame.context, frame.visiting)
        Flow.new(name, exits, facts_for(frame.context), :bound)
      end

      private def narrow_reassigned(
        current : Resolution,
        step : Flow::Reassigned,
        name : String,
        frame : Frame,
      ) : Resolution
        key = variable_key(name, frame.context)
        values = Array(Resolution).new(step.values.size + 1)
        values << current unless step.definite
        bound = seeded(frame.locals, name, current, Binding.at_step(step.within))
        seeded_frame = frame.visited(key).with_locals(bound)
        step.values.each do |item|
          inner = seeded_frame.at(step.within + item.path)
          typed = value_type(item.value, frame.locals) ||
                  remember_value(item.value, type_of(item.value, inner), frame.locals)
          values << converted(item.value, name, typed, frame)
        end
        @unions.union(values)
      end

      private def narrow_or_assigned(
        current : Resolution,
        step : Flow::OrAssigned,
        name : String,
        frame : Frame,
      ) : Resolution
        present = @narrowing.truthy(current)
        typed = compounded(current, step, name, frame)
        return typed if present.is_a?(TypeRef) && present.is?(:nil)

        @unions.union([present, typed] of Resolution)
      end

      private def compounded(
        current : Resolution,
        step : Flow::OrAssigned | Flow::AndAssigned,
        name : String,
        frame : Frame,
      ) : Resolution
        key = variable_key(name, frame.context)
        bound = seeded(frame.locals, name, current, Binding.at_step(step.within))
        seeded_frame = frame.at(step.within).visited(key).with_locals(bound)
        typed = value_type(step.value, frame.locals) ||
                remember_value(step.value, type_of(step.value, seeded_frame), frame.locals)
        converted(step.value, name, typed, frame)
      end

      private def merged(
        current : Resolution,
        step : Flow::Merged,
        name : String,
        frame : Frame,
      ) : Resolution
        @unions.union(step.paths.map { |steps| narrow(current, name, steps, frame) })
      end

      private def from_active_rescue(
        rescued : Crystal::Rescue?,
        context : Syntax::Context,
      ) : Resolution?
        return unless rescued && context.ancestors.any?(&.same?(rescued))

        rescued_type(rescued, context)
      end

      private def from_rescue(rescued : Crystal::Rescue?, context : Syntax::Context) : Resolution?
        rescued_type(rescued, context) if rescued
      end

      private def from_parameter(
        name : String,
        definition : Crystal::Def?,
        context : Syntax::Context,
      ) : Resolution?
        return unless definition
        options = definition.double_splat
        return TypeRef.of(:named_tuple).copy_with(bare: true) if options && options.name == name

        parameter = definition.args.find(&.name.==(name))
        return unless parameter

        restriction = parameter.restriction
        unless restriction
          unknown = Unknown.new(:no_annotation, "parameter #{name} has no type restriction")
          splat = definition.splat_index == definition.args.index(parameter)
          return splat ? TypeRef.unsized_tuple(unknown) : unknown
        end
        written = Syntax::TypeReader.read(restriction)
        typed = @types.resolve(written, Scope.of(context))
        return typed unless definition.splat_index == definition.args.index(parameter)
        if written.is_a?(Syntax::Splat)
          return Unknown.new(:splatted, "`#{name}` holds one value per call argument")
        end

        typed.is_a?(Unknown) ? typed : TypeRef.unsized_tuple(typed)
      end

      private def from_block_arg(
        name : String,
        definition : Crystal::Def?,
        context : Syntax::Context,
      ) : Resolution?
        return unless definition
        block_arg = definition.block_arg
        return unless block_arg && block_arg.name == name

        restriction = block_arg.restriction
        unless restriction
          return Unknown.new(:no_annotation, "block parameter #{name} has no type restriction")
        end

        written(restriction, context)
      end

      private def named_collection(
        node : Crystal::ArrayLiteral,
        name : Crystal::ASTNode,
        frame : Frame,
      ) : Resolution
        bare = bare_generic(name, 1, frame.context)
        return bare unless bare.is_a?(Index::Identity)

        elements(node.elements, frame) do |inner|
          TypeRef.new(bare, [inner] of Resolution)
        end
      end

      private def named_hash(
        node : Crystal::HashLiteral,
        name : Crystal::ASTNode,
        frame : Frame,
      ) : Resolution
        bare = bare_generic(name, 2, frame.context)
        return bare unless bare.is_a?(Index::Identity)

        parts = entry_types(node, frame)
        parts.is_a?(Unknown) ? parts : TypeRef.new(bare, parts)
      end

      private def bare_generic(
        name : Crystal::ASTNode,
        arity : Int32,
        context : Syntax::Context,
      ) : Resolution | Index::Identity
        resolved = written(name, context)
        return resolved unless resolved.is_a?(TypeRef) && resolved.arguments.empty?

        type_vars = @types.type_vars_of(resolved.identity)
        return resolved if type_vars.empty?
        return resolved.identity if type_vars.size == arity

        Unknown.new(
          :no_annotation,
          "`#{name}` has #{type_vars.size} type variables, a literal with #{arity} infers them"
        )
      end

      private def converted(
        value : Crystal::ASTNode,
        name : String,
        typed : Resolution,
        frame : Frame,
      ) : Resolution
        return typed unless typed.is_a?(TypeRef)
        return typed unless LiteralTarget.autocastable?(value)

        declared = declared_local(name, frame.context)
        return typed if declared.is_a?(NotDeclared)

        literal_target.choose(typed, [declared])
      end

      private def literal_target : LiteralTarget
        @literal_target ||= LiteralTarget.new(@methods)
      end

      private def written(type : Crystal::ASTNode, context : Syntax::Context) : Resolution
        resolved(Syntax::TypeReader.read(type), context)
      end

      private def from_declaration(name : String, context : Syntax::Context) : Resolution?
        declared = declared_local(name, context)
        declared.is_a?(NotDeclared) ? nil : declared
      end

      private def from_block_parameter(
        name : String,
        frame : Frame,
      ) : Resolution?
        key = variable_key(name, frame.context)
        return key.cycle if frame.visiting.includes?(key)

        block_parameter(name, frame.visited(key))
      end

      private def from_assignments(
        name : String,
        facts : BodyFacts,
        frame : Frame,
        steps : Array(Flow::Step),
      ) : Resolution
        assignments = facts.assigned(name)
        if assignments.empty?
          return Unknown.new(
            :no_annotation, "#{name} is not a parameter and is never assigned here"
          )
        end
        if steps.any? { |step| Narrowing.assigning?(step) }
          return TypeRef.of(:nil)
        end

        assignments = same_block(assignments, facts.reassigned(name), frame.context)
        assigned = Array(Resolution).new(assignments.size)
        key = variable_key(name, frame.context)
        assignments.each do |value|
          typed = value_type(value, frame.locals) ||
                  remember_value(value, type_of(value, frame.visited(key)), frame.locals)
          assigned << typed
        end
        @unions.union(assigned)
      end
    end
  end
end
