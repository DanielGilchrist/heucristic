require "compiler/crystal/syntax"
require "../index/sites"
require "../index/workspace"
require "../index/accessor"
require "../resolve/methods"
require "../resolve/types"
require "../resolve/scope"
require "../resolve/receiver"
require "./branch_types"
require "./finding"
require "./outcome"
require "./skip"
require "./settled"
require "./macro_uses"
require "../syntax/well_known"
require "../index/synthesized"
require "../index/evident"
require "./macro_arguments"
require "./fit"
require "./environment"
require "../index/macro_hook"

module Heucristic
  module Check
    class Calls
      record Virtual, defs : Array(Index::Def), complete : Bool
      record Below, levels : Resolve::SharedLevels, complete : Bool

      @workspace : Index::Workspace
      @types : Resolve::Types
      @methods : Resolve::Methods
      @receiver : Resolve::Receiver
      @settled : Settled
      @fit : Fit

      def initialize(@environment : Environment) : Nil
        @workspace = @environment.workspace
        @types = @environment.types
        @methods = @environment.methods
        @receiver = @environment.receiver
        @settled = @environment.settled
        @fit = @environment.fit
        @mixed_in = Hash(String, Array(Index::Def)).new
        @below = Hash(Index::Identity, Below).new
      end

      def run(sites : Index::Sites) : Outcome
        findings = Array(Finding).new
        checked = 0
        tally = Tally.new
        uncompiled = @settled.uncompiled_file?(sites.path)
        sites.calls.each do |site|
          skip = if uncompiled
                   Skip::FileNotCompiled
                 else
                   check(site, sites.text, findings, tally.unknown_receivers, tally.unsettled_types)
                 end
          if skip
            tally.skips[skip] += 1
            tally.macro_calls[site.call.name] += 1 if skip.macro_invocation?
            tally.examples[skip] ||= Examples.at(sites.path, site.call.name_location)
          else
            checked += 1
          end
        end
        Outcome.new(findings, checked, tally)
      end

      private def check(
        site : Syntax::Uses::CallSite,
        text : Document::Text,
        findings : Array(Finding),
        unknown : Hash(String, Int32),
        unsettled : Hash(String, Int32),
      ) : Skip?
        call = site.call
        location = call.name_location
        return Skip::NoLocation unless location
        enclosing = site.context.ancestors[0...-1]
        return Skip::MacroArguments if MacroArguments.within?(enclosing, site.context, @environment)
        return Skip::PendingSpec if site.context.in_pending?
        if site.context.select_condition?(call)
          timeout = call.obj.nil? && Syntax::WellKnown::Timeout.named?(call.name)
          return Skip::SelectCondition if timeout
        end
        return Skip::ChainedComparison if Resolve::Receiver.chained_comparison?(call)

        span = text.span_at(location, call.name_size)
        return Skip::NoLocation unless span

        macros = @workspace.macros(call.name)
        if !macros.empty? && call.obj.nil?
          precedence = @receiver.macro_precedence(call, site.context)
          return Skip::MacroInvocation if precedence.undecided?
          if precedence.macro? || !method_named?(call.name, site.context)
            within = visible(macros, call, site.context)
            if within.none?(&.accepts?(call)) && defined_below?(call, site.context)
              return Skip::TypeHasSubclasses
            end
            return macro_call(call, within, span, findings)
          end
        end

        known = Syntax::WellKnown.from_name(call.name)
        if known.try(&.unchecked?)
          return orphan(known, call, site.context, span, findings) ? nil : Skip::OrphanOutsideDef
        end

        receiver = @receiver.of_call(call, site.context)
        return if abstract_instantiation(known, call, receiver, span, findings)
        return Skip::Unreachable if receiver.is_a?(Resolve::TypeRef) && receiver.is?(:no_return)
        if receiver.is_a?(Resolve::Unknown)
          if call.obj.nil? && @receiver.yield_scope(site.context).is_a?(Resolve::Unknown)
            return Skip::YieldScopeUnknown
          end

          unknown[receiver.to_s] += 1
          return Skip::ReceiverUnknown
        end
        if receiver.is_a?(Resolve::UnionRef)
          return Skip::ImplicitObject if call.obj.nil?

          return union_receiver(receiver, call, site.context, span, findings)
        end

        defs = definitions(receiver, call, site.context)
        if defs.is_a?(Skip)
          unsettled[described(receiver)] += 1 if defs.type_unsettled?
          return defs
        end
        if defs.is_a?(Virtual)
          return if !defs.complete && !defs.defs.empty?

          defs = defs.defs
        end
        if defs.empty?
          return Skip::MacroInvocation unless macros.empty?
          return Skip::MacroInvocation if inherited_macro?(receiver, call.name)

          remedy = Respell.new(call, site.context)
          findings << Finding.new(:undefined_method, undefined(call, receiver), span, remedy)
          return
        end
        return if visibility(defs, call, receiver, site.context, span, findings)

        shape(defs, call, receiver, site.context, span, findings)
        nil
      end

      private def visibility(
        defs : Array(Index::Def),
        call : Crystal::Call,
        receiver : Resolve::Resolution,
        context : Syntax::Context,
        span : Document::Span,
        findings : Array(Finding),
      ) : Bool
        obj = call.obj
        return false if obj.nil?
        return false if obj.is_a?(Crystal::Var) && Syntax::WellKnown::SelfName.named?(obj.name)

        if defs.all?(&.visibility.private?)
          message = "private method '#{call.name}' called for #{described(receiver)}"
          findings << Finding.new(:private_call, message, span)
          return true
        end
        guarded = defs.all? do |entry|
          entry.visibility.protected? && entry.name == call.name &&
            @methods.protected_from?(entry, context.owner)
        end
        return false unless guarded

        message = "protected method '#{call.name}' called for #{definer_of(defs[0], receiver)}"
        findings << Finding.new(:protected_call, message, span)
        true
      end

      private def macro_call(
        call : Crystal::Call,
        macros : Array(Index::MacroDef),
        span : Document::Span,
        findings : Array(Finding),
      ) : Skip?
        return Skip::MacroInvocation unless @settled.expanded? && macros.size == 1
        return Skip::MacroInvocation if call.args.any? { |arg| splat?(arg) } || call.block_arg

        complaint = macros[0].complaint(call)
        findings << Finding.new(:macro_argument, complaint, span) if complaint
        nil
      end

      private def visible(
        macros : Array(Index::MacroDef),
        call : Crystal::Call,
        context : Syntax::Context,
      ) : Array(Index::MacroDef)
        within = @receiver.of_call(call, context)
        within = within.of if within.is_a?(Resolve::MetaRef)
        levels = if within.is_a?(Resolve::TypeRef)
                   @methods.levels(within.identity)
                 else
                   Array(Index::Identity).new
                 end
        levels += @methods.top_level_modules
        macros.select do |entry|
          owner = entry.owner
          owner.is_a?(Index::TopLevel) || levels.includes?(owner)
        end
      end

      private def defined_below?(call : Crystal::Call, context : Syntax::Context) : Bool
        receiver = @receiver.of_call(call, context)
        type = receiver.is_a?(Resolve::MetaRef) ? receiver.of : receiver
        return false unless type.is_a?(Resolve::TypeRef)

        @settled.descendants(type.identity).any? do |descendant|
          !@methods.named_on(as_descendant(type, descendant), call.name, context.path).empty?
        end
      end

      private def method_named?(name : String, context : Syntax::Context) : Bool
        return true unless top_level(name, context).empty?

        receiver = @receiver.of_call(Crystal::Call.new(nil, name), context)
        return true if receiver.is_a?(Resolve::Unknown)
        return true if receiver.is_a?(Resolve::UnionRef) || receiver.is_a?(Resolve::TypeVar)

        !@methods.named_on(receiver, name).empty?
      end

      private def orphan(
        known : Syntax::WellKnown?,
        call : Crystal::Call,
        context : Syntax::Context,
        span : Document::Span,
        findings : Array(Finding),
      ) : Bool
        return false unless known && call.obj.nil?
        definition = context.def_node
        owner = context.owner
        return false unless definition && owner.is_a?(Index::Identity)
        return false if Syntax::WellKnown::Initialize.named?(definition.name)
        return false unless @settled.declared?(owner)

        metaclass = !definition.receiver.nil?
        case known
        in .super?
          return false if @workspace.module?(owner)

          levels = metaclass ? @methods.class_levels(owner) : @methods.levels(owner)
          above = levels[1..]
          return false if above.empty?

          found = @workspace.named(definition.name).any? do |entry|
            entry.receiver.metaclass? == metaclass && above.includes?(entry.owner)
          end
          return true if found || (metaclass && extended_with?(owner, definition.name))

          top = above.reverse.find { |level| superclass_level?(level) } || above.last
          message = "undefined method '#{definition.name}' for #{top}"
          findings << Finding.new(:no_superclass_method, message, span)
        in .previous_def?
          earlier = @workspace.named(definition.name).count do |entry|
            entry.receiver.metaclass? == metaclass && entry.owner == owner
          end
          return true if earlier > 1 || macro_made?(owner)

          message = "there is no previous definition of '#{definition.name}'"
          findings << Finding.new(:no_previous_def, message, span)
        in .allocate?, .new?, .initialize?, .self_name?, .dup?, .clone?, .timeout?, .pending?
          return false
        end
        true
      end

      private def extended_with?(owner : Index::Identity, name : String) : Bool
        type = Resolve::TypeRef.new(owner, Array(Resolve::Resolution).new)
        @methods.named_on(Resolve::MetaRef.new(type), name).any?(&.receiver.instance?)
      end

      private def macro_made?(owner : Index::Identity) : Bool
        return true unless @settled.generated_free?(owner)

        @workspace.namespaces(owner).any? do |entry|
          @workspace.sites(entry.path).try(&.calls.any? { |site| declares?(site, owner) })
        end
      end

      private def declares?(site : Syntax::Uses::CallSite, owner : Index::Identity) : Bool
        context = site.context
        return false unless context.def_node.nil? && context.owner == owner && site.call.obj.nil?

        Index::MacroCall.fitting(site.call, @workspace).any?(&.effect.declaring?)
      end

      private def superclass_level?(level : Index::Identity) : Bool
        @settled.compiled_level?(level) &&
          @workspace.namespaces(level).any?(Index::ClassNamespace)
      end

      private def abstract_instantiation(
        known : Syntax::WellKnown?,
        call : Crystal::Call,
        receiver : Resolve::Resolution,
        span : Document::Span,
        findings : Array(Finding),
      ) : Bool
        return false unless known.try(&.new?) && call.obj.is_a?(Crystal::Path)
        return false unless receiver.is_a?(Resolve::MetaRef)
        of = receiver.of
        return false unless of.is_a?(Resolve::TypeRef)
        return false unless @settled.type?(of.identity)

        entry = @workspace.namespaces(of.identity).select(Index::ClassNamespace).first?
        return false unless entry && entry.abstract_type
        return false if constructor_written?(of.identity)

        kind = entry.kind.struct? ? "struct" : "class"
        message = "can't instantiate abstract #{kind} #{of.identity}"
        findings << Finding.new(:abstract_instantiated, message, span)
        true
      end

      private def constructor_written?(identity : Index::Identity) : Bool
        written = false
        @workspace.each_named(Syntax::WellKnown::New.method_name, identity) do |entry|
          written ||= entry.receiver.metaclass?
        end
        written
      end

      private def union_receiver(
        receiver : Resolve::UnionRef,
        call : Crystal::Call,
        context : Syntax::Context,
        span : Document::Span,
        findings : Array(Finding),
      ) : Skip?
        missing = nil.as(Resolve::TypeRef?)
        receiver.members.each do |member|
          return Skip::UnionMemberNotType unless member.is_a?(Resolve::TypeRef)
          return Skip::TypeUnsettled unless @settled.type?(member.identity)

          defined = member_defined?(member, call, context)
          return defined if defined.is_a?(Skip)

          missing ||= member unless defined
        end
        return unless missing
        return Skip::MacroInvocation unless @workspace.macros(call.name).empty?
        return unless returned?(missing, call, context)

        message = String.build do |io|
          io << "undefined method '" << call.name << "' for " << missing
          io << " (compile-time type is (" << receiver << "))"
        end
        findings << Finding.new(:undefined_on_member, message, span)
        nil
      end

      private def returned?(
        member : Resolve::TypeRef,
        call : Crystal::Call,
        context : Syntax::Context,
      ) : Bool
        proven = @environment.proven.of_call(call, context)
        proven.is_a?(Resolve::Unknown) || Resolve::UnionRef.members_of(proven).includes?(member)
      end

      private def member_defined?(
        member : Resolve::TypeRef,
        call : Crystal::Call,
        context : Syntax::Context,
      ) : Bool | Skip
        return true unless @methods.named_on(member, call.name, context.path).empty?

        found = typed_definitions(member, member.identity, call, context)
        case found
        in Skip              then found
        in Virtual           then !found.defs.empty?
        in Array(Index::Def) then !found.empty?
        end
      end

      private def definitions(
        receiver : Resolve::Resolution,
        call : Crystal::Call,
        context : Syntax::Context,
      ) : Array(Index::Def) | Skip | Virtual
        case receiver
        in Resolve::Unknown    then Skip::ReceiverUnknown
        in Resolve::UnionRef   then Skip::UnionMemberNotType
        in Resolve::TypeVar    then Skip::ReceiverTypeVar
        in Resolve::ProgramRef then program_definitions(call, context)
        in Resolve::TypeRef
          typed_definitions(receiver, receiver.identity, call, context)
        in Resolve::MetaRef
          of = receiver.of
          case of
          in Resolve::TypeVar  then Skip::ReceiverTypeVar
          in Resolve::UnionRef then Skip::UnionMemberNotType
          in Resolve::TypeRef  then typed_definitions(receiver, of.identity, call, context)
          end
        end
      end

      private def program_definitions(
        call : Crystal::Call,
        context : Syntax::Context,
      ) : Array(Index::Def) | Skip
        return Skip::ProgramUnsettled unless @settled.program?
        return Skip::YieldScopeUnknown if @receiver.yield_scope(context).is_a?(Resolve::Unknown)

        found = top_level(call.name, context)
        found.concat(@methods.named_on(object_type, call.name, context.path))
        top_level_mixed_in(call.name, found)
      end

      private def top_level_mixed_in(name : String, found : Array(Index::Def)) : Array(Index::Def)
        cached = @mixed_in[name]?
        found.concat(cached || (@mixed_in[name] = mixed_in(name)))
      end

      private def mixed_in(name : String) : Array(Index::Def)
        found = Array(Index::Def).new
        @workspace.mixins_of(Index::TopLevel.new).each do |mixin|
          target = mixin.target
          next unless target.is_a?(Syntax::Type)

          scope = Resolve::Scope.of(Index::TopLevel.new, mixin.path)
          resolved = @types.resolve_lexically(target, scope)
          next unless resolved.is_a?(Resolve::TypeRef)

          found.concat(@methods.named_on(resolved, name))
        end
        found
      end

      private def typed_definitions(
        receiver : Resolve::Resolved,
        type : Index::Identity,
        call : Crystal::Call,
        context : Syntax::Context,
      ) : Array(Index::Def) | Skip | Virtual
        return Skip::TypeUnsettled unless @settled.type?(type)
        if receiver.is_a?(Resolve::MetaRef) && @workspace.module?(type)
          return Skip::TypeHasSubclasses if Resolve::ClassReach.of(call.obj).subclasses?
        end
        if @settled.extended?(type) && !written_class?(receiver, call)
          return virtual_definitions(receiver, type, call, context)
        end
        if receiver.is_a?(Resolve::TypeRef)
          return Skip::AbstractNeverExtended if @methods.abstract_class?(type)
          if @methods.never_included?(type)
            return Skip::ModuleNeverIncluded unless @methods.extends_itself?(type)

            receiver = Resolve::MetaRef.new(receiver)
            if @methods.named_on(receiver, call.name, context.path).empty? &&
               @methods.extended_elsewhere?(type)
              return Skip::ModuleExtendedElsewhere
            end
          end
          return Skip::AnyClass if receiver.is_a?(Resolve::TypeRef) && receiver.is?(:class)
        end

        defs = @methods.named_on(receiver, call.name, context.path)
        if receiver.is_a?(Resolve::TypeRef) && @workspace.module?(type)
          if defs.empty?
            return Skip::TypeHasSubclasses if included_somewhere?(receiver, call, context)
          elsif call.obj
            defs = defs | included_definitions(receiver, call, context)
          end
        end
        return defs unless call.obj.nil?
        return Skip::ProgramUnsettled unless @settled.program?
        return Skip::YieldScopeUnknown if @receiver.yield_scope(context).is_a?(Resolve::Unknown)

        defs.concat(top_level(call.name, context))
        top_level_mixed_in(call.name, defs)
      end

      private def written_class?(receiver : Resolve::Resolved, call : Crystal::Call) : Bool
        receiver.is_a?(Resolve::MetaRef) && call.obj.is_a?(Crystal::Path | Crystal::Generic)
      end

      private def included_somewhere?(
        receiver : Resolve::TypeRef,
        call : Crystal::Call,
        context : Syntax::Context,
      ) : Bool
        @methods.types_below(receiver.identity).any? do |below|
          !@settled.type?(below) ||
            !@methods.named_on(as_descendant(receiver, below), call.name, context.path).empty?
        end
      end

      private def included_definitions(
        receiver : Resolve::TypeRef,
        call : Crystal::Call,
        context : Syntax::Context,
      ) : Array(Index::Def)
        @methods.types_below(receiver.identity).flat_map do |below|
          @methods.named_on(as_descendant(receiver, below), call.name, context.path)
        end
      end

      private def virtual_definitions(
        receiver : Resolve::Resolved,
        type : Index::Identity,
        call : Crystal::Call,
        context : Syntax::Context,
      ) : Skip | Virtual
        return Skip::TypeHasSubclasses if call.obj.nil?

        defs = @methods.named_on(receiver, call.name, context.path)
        below = @below[type] ||= settled_below(type)
        defs.concat(below_named(below, receiver, call.name, context.path))
        return Skip::TypeUnsettled if defs.empty? && !below.complete

        Virtual.new(defs.uniq!(&.object_id), below.complete && @settled.project_type?(type))
      end

      private def settled_below(type : Index::Identity) : Below
        descendants = @settled.descendants(type)
        settled = descendants.select do |descendant|
          @settled.type?(descendant) || @settled.declared?(descendant)
        end
        Below.new(@methods.shared_levels(settled), settled.size == descendants.size)
      end

      private def below_named(
        below : Below,
        receiver : Resolve::Resolved,
        name : String,
        path : String?,
      ) : Array(Index::Def)
        unless receiver.is_a?(Resolve::MetaRef)
          return @methods.named_in(below.levels, name, :instance, path)
        end
        found = @methods.named_in(below.levels, name, :metaclass, path)
        return found unless Syntax::WellKnown::New.named?(name)

        found.concat(@methods.constructors_of(below.levels, path))
      end

      private def as_descendant(
        receiver : Resolve::Resolved,
        descendant : Index::Identity,
      ) : Resolve::Resolved
        typed = Resolve::TypeRef.new(descendant, Array(Resolve::Resolution).new)
        receiver.is_a?(Resolve::MetaRef) ? Resolve::MetaRef.new(typed) : typed
      end

      private def top_level(name : String, context : Syntax::Context) : Array(Index::Def)
        @workspace.named(name).select do |entry|
          entry.owner.is_a?(Index::TopLevel) && entry.visible_from?(context.path)
        end
      end

      private def object_type : Resolve::TypeRef
        Resolve::TypeRef.of(:object)
      end

      private def inherited_macro?(receiver : Resolve::Resolution, name : String) : Bool
        return false unless receiver.is_a?(Resolve::MetaRef)

        of = receiver.of
        return false unless of.is_a?(Resolve::TypeRef)

        levels = @methods.levels(of.identity)
        @workspace.macros(name).any?(&.owner.in?(levels))
      end

      private def undefined(call : Crystal::Call, receiver : Resolve::Resolution) : String
        return "undefined method '#{call.name}' for #{described(receiver)}" if call.obj

        "undefined local variable or method '#{call.name}' for #{described(receiver)}"
      end

      private def definer_of(entry : Index::Def, receiver : Resolve::Resolution) : String
        owner = entry.owner
        type = receiver.is_a?(Resolve::MetaRef) ? receiver.of : receiver
        inherited = type.is_a?(Resolve::TypeRef) && type.identity != owner
        return described(receiver) if owner.is_a?(Index::TopLevel) || !inherited

        entry.receiver.metaclass? ? "#{owner}.class" : owner.to_s
      end

      private def described(receiver : Resolve::Resolution) : String
        if receiver.is_a?(Resolve::MetaRef) || receiver.is_a?(Resolve::ProgramRef)
          return receiver.to_s
        end
        virtual = receiver.is_a?(Resolve::TypeRef) && @settled.extended?(receiver.identity)
        return "#{receiver}+" if virtual

        receiver.to_s
      end

      private def shape(
        defs : Array(Index::Def),
        call : Crystal::Call,
        receiver : Resolve::Resolution,
        context : Syntax::Context,
        span : Document::Span,
        findings : Array(Finding),
      ) : Nil
        return if call.args.any? { |arg| splat?(arg) }
        return if call.block_arg
        return if Syntax::WellKnown::New.named?(call.name) && !constructor_known?(receiver)
        keyworded = call.named_args.try { |named| !named.empty? } || false
        if keyworded || defs.any? { |entry| keyword_parameters?(entry) }
          return named_arguments(defs, call, context, span, findings)
        end

        count = call.args.size
        fitting = defs.select(&.arity.accepts?(count))
        qualified = defs[0].qualified
        if fitting.empty?
          expected = defs.map(&.arity.expected).uniq!.join(", ")
          message = String.build do |io|
            io << "wrong number of arguments for '" << qualified << "' (given " << count
            io << ", expected " << expected << ')'
          end
          findings << Finding.new(:wrong_arity, message, span)
          return
        end

        return if fitting.any?(&.macro_body)
        given = !call.block.nil?
        if fitting.none?(&.callable?(given))
          message = String.build do |io|
            io << '\'' << qualified << "' is " << (given ? "not " : "")
            io << "expected to be invoked with a block, but " << (given ? "a block" : "no block")
            io << " was given"
          end
          findings << Finding.new(:block_mismatch, message, span)
          return
        end

        matching = fitting.select(&.callable?(given))
        argument_types(matching, call, context, span, findings)
      end

      private def named_arguments(
        defs : Array(Index::Def),
        call : Crystal::Call,
        context : Syntax::Context,
        span : Document::Span,
        findings : Array(Finding),
      ) : Nil
        return unless defs.size == 1

        entry = defs[0]
        shape = @receiver.shape_of(call, context)
        complaint = shape.complaint(entry)
        suppressed = case complaint
                     in Index::NoParameter                              then false
                     in Index::AlreadySpecified, Index::MissingArgument then entry.arity.splat
                     in Nil                                             then return
                     end
        return if suppressed

        findings << Finding.new(:named_argument, complaint.to_s, span)
      end

      private def argument_types(
        fitting : Array(Index::Def),
        call : Crystal::Call,
        context : Syntax::Context,
        span : Document::Span,
        findings : Array(Finding),
      ) : Nil
        return if fitting.empty?

        shape = @receiver.shape_of(call, context)
        rejections = Array(Resolve::Methods::Rejected).new(fitting.size)
        fitting.each do |entry|
          rejected = @methods.rejected_argument(entry, shape, admission: :check)
          return unless rejected
          argument = call.args[rejected.index]?
          return if argument.is_a?(Crystal::NumberLiteral) && @fit.numeric?(rejected.expected)

          rejections << rejected
        end
        return if fitting.size > 1 && @methods.shared_between?(fitting, shape)

        qualified = fitting[0].qualified
        message = String.build do |io|
          if fitting.size == 1
            rejected = rejections[0]
            io << "expected argument #" << (rejected.index + 1) << " to '" << qualified
            io << "' to be " << rejected.expected << ", not " << rejected.actual
          else
            io << "no overload matches '" << qualified << "' with type"
            io << (shape.types.size == 1 ? " " : "s ")
            shape.types.join(io, ", ")
            io << "\n\nOverloads are:"
            fitting.each { |entry| io << "\n - " << entry.signature }
          end
        end
        findings << Finding.new(:type_mismatch, message, span)
      end

      private def splat?(node : Crystal::ASTNode) : Bool
        node.is_a?(Crystal::Splat) || node.is_a?(Crystal::DoubleSplat)
      end

      private def keyword_parameters?(entry : Index::Def) : Bool
        entry.parameters.any? do |parameter|
          parameter.kind.keyword? || parameter.kind.double_splat?
        end
      end

      private def constructor_known?(receiver : Resolve::Resolution) : Bool
        return false unless receiver.is_a?(Resolve::MetaRef)
        of = receiver.of
        return false unless of.is_a?(Resolve::TypeRef)

        return false if @workspace.enum?(of.identity) || lib_member?(of.identity)

        @settled.generated_free?(of.identity)
      end

      private def lib_member?(identity : Index::Identity) : Bool
        parent = identity.parent
        parent.is_a?(Index::Identity) && @workspace.lib?(parent)
      end
    end
  end
end
