require "./shared_levels"
require "./admission"
require "./literal_fit"
require "./precision"
require "./compiled"
require "../index/def"
require "../index/argument_check"
require "../index/workspace"
require "../syntax/type"
require "../syntax/slot"
require "../index/restriction"
require "../syntax/well_known"
require "./types"
require "./descendants"
require "./strictness"

module Heucristic
  module Resolve
    class Methods
      LEAF_LIMIT  = 64
      SPLIT_LIMIT = 64

      record Rejected, index : Int32, expected : Resolution, actual : Resolved

      record Covering, defs : Array(Index::Def), complete : Bool

      record NoParameter

      record Reach, type : Index::Identity, metaclass : Bool do
        def reaches?(entry : Index::Def) : Bool
          metaclass ? entry.receiver.metaclass? : entry.receiver.instance?
        end
      end

      record Overloads,
        accepting : Array(Index::Def),
        narrower : Array(Index::Def),
        cover : Covering? do
        def all : Array(Index::Def)
          accepting + narrower
        end
      end

      private enum Descent
        Open
        Settled
      end

      struct CallShape
        record Argument, type : Resolution, precision : Precision do
          def bound? : Bool
            precision.bound?
          end

          def with_type(replacement : Resolution) : Argument
            Argument.new(replacement, precision)
          end
        end

        getter name : String
        getter given : Int32
        getter? block : Bool
        getter arguments : Array(Argument)
        getter types : Array(Resolution)
        getter named : Array(Binding)
        getter? implicit : Bool
        getter caller_path : String?

        def_equals_and_hash name, given, block?, arguments, named, implicit?, caller_path

        def initialize(
          @name : String,
          @given : Int32,
          @block : Bool,
          @arguments : Array(Argument) = Array(Argument).new,
          @named : Array(Binding) = Array(Binding).new,
          @implicit : Bool = false,
          @caller_path : String? = nil,
        ) : Nil
          @types = @arguments.map(&.type)
        end

        def self.of_types(name : String, types : Array(Resolution), block : Bool) : CallShape
          arguments = types.map { |type| Argument.new(type, :bound) }
          new(name, types.size, block, arguments)
        end

        def with_types(replacements : Array(Resolution)) : CallShape
          replaced = arguments.map_with_index do |argument, index|
            argument.with_type(replacements[index])
          end
          CallShape.new(name, given, block?, replaced, named, implicit?, caller_path)
        end

        def with_named(replacements : Array(Binding)) : CallShape
          CallShape.new(name, given, block?, arguments, replacements, implicit?, caller_path)
        end

        def named?(external_name : String) : Bool
          named.any? { |binding| binding.name == external_name }
        end

        def bound?(index : Int32) : Bool
          arguments[index].bound?
        end

        def accepts?(entry : Index::Def) : Bool
          positional_satisfied?(entry) && entry.callable?(block?) && keywords_satisfied?(entry)
        end

        def complaint(entry : Index::Def) : Index::ArgumentComplaint?
          Index::ArgumentCheck.new(entry.parameters, given, named.map(&.name)).complaint
        end

        private def positional_satisfied?(entry : Index::Def) : Bool
          positional = entry.parameters.select(&.kind.positional?)
          by_name = positional.count { |parameter| named?(parameter.external_name) }
          required = positional.count { |parameter| parameter.default.nil? }
          required_by_name = positional.count do |parameter|
            parameter.default.nil? && named?(parameter.external_name)
          end
          return false if given + by_name > positional.size && !entry.arity.splat

          given >= required - required_by_name
        end

        private def keywords_satisfied?(entry : Index::Def) : Bool
          required = entry.parameters.all? do |parameter|
            next true unless parameter.kind.keyword?

            parameter.default || named?(parameter.external_name)
          end
          return false unless required
          return true if entry.parameters.any?(&.kind.double_splat?)

          named.all? do |binding|
            entry.parameters.any? do |parameter|
              next false unless parameter.kind.keyword? || parameter.kind.positional?

              parameter.external_name == binding.name
            end
          end
        end
      end

      @includers : Hash(Index::Identity, Array(Index::Identity))?

      def initialize(@workspace : Index::Workspace, @types : Types) : Nil
        @including = Array(Index::Identity).new
        @includers = nil
        @compiled = Compiled::NONE
        @descendants = Descendants.new(@workspace, @types)
        @concrete = Hash(Index::Identity, Array(Index::Identity)).new
        @levels = Hash(Index::Identity, Array(Index::Identity)).new
        @extended = Hash(Index::Identity, Index::MixinOrder::Declared).new
      end

      def compiled(map : Compiled) : Nil
        @compiled = map
        @types.compiled(map)
        @levels.clear
      end

      def descendants : Descendants
        @descendants
      end

      def invalidate : Nil
        @includers = nil
        @descendants.invalidate
        @concrete.clear
        @levels.clear
        @extended.clear
      end

      def overloads(receiver : Resolution, call : CallShape) : Overloads
        overloads(receiver, call, accepting_each(receiver, call))
      end

      def overloads(
        receiver : Resolution,
        call : CallShape,
        found : Array(Index::Def),
      ) : Overloads
        cover = covering(receiver, call)
        accepting = cover ? cover.defs : found
        if accepting.empty? || !separable?(call)
          return Overloads.new(accepting, Array(Index::Def).new, cover)
        end

        narrower = members_of(call).flat_map { |member| reached_by_subtypes(receiver, member) }
        Overloads.new(accepting, narrower.uniq! - accepting, cover)
      end

      def class_macros(receiver : Resolution, call : CallShape) : Array(Index::MacroDef)
        found = Array(Index::MacroDef).new
        return found unless receiver.is_a?(MetaRef)

        of = receiver.of
        return found unless of.is_a?(TypeRef)

        owners = macro_owners(of.identity)
        @workspace.macros(call.name).select do |entry|
          owner = entry.owner
          owner.is_a?(Index::Identity) && owners.includes?(owner) &&
            entry.arity.accepts?(call.given)
        end
      end

      def dispatch(receiver : Resolution, call : CallShape) : Array(Index::Def)
        found = lookup(receiver, call)
        return virtual_lookup(receiver, call) if found.empty?
        return reached_by_member(receiver, call) if receiver.is_a?(UnionRef)

        overloads(receiver, call).all
      end

      def covering(receiver : Resolution, call : CallShape) : Covering?
        reach = reach_of(receiver)
        return if reach.nil? || constructing?(reach, call)
        return unless partial?(reach, receiver, call)

        count = leaf_count(call)
        return Covering.new(Array(Index::Def).new, false) if count > LEAF_LIMIT

        leaves = leaf_calls(call)
        return unless diverge?(receiver, leaves)
        if reach.metaclass && !extended_methods(reach.type, call).empty?
          return Covering.new(Array(Index::Def).new, false)
        end

        walk(reach, receiver, call, leaves)
      end

      def construction_leaves(receiver : Resolution, call : CallShape) : Array(CallShape)?
        reach = reach_of(receiver)
        return unless reach && constructing?(reach, call)
        return if leaf_count(call) > LEAF_LIMIT

        leaves = leaf_calls(call)
        leaves if leaves.size > 1 && diverge?(receiver, leaves)
      end

      def virtual_lookup(receiver : Resolution, call : CallShape) : Array(Index::Def)
        found = Array(Index::Def).new
        virtual_receivers(receiver, call.caller_path).each do |below|
          defs = lookup(below, call)
          return Array(Index::Def).new if defs.empty?

          found.concat(defs)
        end
        found.uniq!
      end

      def virtual_receivers(receiver : Resolution, caller_path : String?) : Array(Resolved)
        base = receiver.is_a?(MetaRef) ? receiver.of : receiver
        return Array(Resolved).new unless base.is_a?(TypeRef) && abstract_class?(base.identity)

        concrete_subclasses(receiver, caller_path)
      end

      def concrete_subclasses(receiver : Resolution, caller_path : String?) : Array(Resolved)
        subclasses(receiver, caller_path) { |type| concrete_descendants(type) }
      end

      def dispatched_subclasses(
        receiver : TypeRef | MetaRef,
        caller_path : String?,
      ) : Array(Resolved)
        subclasses(receiver, caller_path) do |type|
          @descendants.of(type).select do |below|
            !abstract_class?(below) || @descendants.extended?(below)
          end
        end
      end

      def answered_below(
        receiver : TypeRef,
        name : String,
        caller_path : String?,
      ) : Array(Resolution)
        answering = Array(Resolution).new
        return answering unless abstract_class?(receiver.identity)
        return answering unless named_on(receiver, name, caller_path).empty?

        subclasses = concrete_subclasses(receiver, caller_path)
        subclasses.each do |type|
          answering << type unless named_on(type, name, caller_path).empty?
        end
        return answering if answering.empty? || answering.size == subclasses.size

        detail = "only some subclasses of #{receiver} have `#{name}`"
        [Unknown.new(:unresolved_name, detail)] of Resolution
      end

      def concrete_includers(module_type : TypeRef, caller_path : String?) : Array(Resolved)
        concrete = Array(Resolved).new
        types_below(module_type.identity).each do |type|
          next if abstract_class?(type) || !loaded?(type, caller_path)

          concrete << TypeRef.new(type, Array(Resolution).new)
        end
        concrete
      end

      def types_below(type : Index::Identity) : Array(Index::Identity)
        found = Array(Index::Identity).new
        each_below(type) { |below| found << below unless @workspace.module?(below) }
        found.sort_by!(&.name)
      end

      def top_level_modules : Array(Index::Identity)
        @workspace.mixins_of(Index::TopLevel.new).compact_map do |mixin|
          next unless mixin.kind.include?
          target = mixin.target
          next unless target.is_a?(Syntax::Type)

          resolved = @types.resolve_lexically(target, Scope.of(Index::TopLevel.new, mixin.path))
          resolved.identity if resolved.is_a?(TypeRef)
        end
      end

      def each_below(type : Index::Identity, & : Index::Identity ->) : Nil
        seen = Set(Index::Identity).new
        pending = directly_below(type).dup
        while (below = pending.pop?)
          next unless seen.add?(below)

          yield below
          pending.concat(directly_below(below))
        end
      end

      def shared_descendants(
        first : TypeRef,
        second : TypeRef,
        caller_path : String?,
      ) : Array(TypeRef) | Unknown
        unless @workspace.module?(first.identity) || @workspace.module?(second.identity)
          return Array(TypeRef).new
        end

        shared = Array(Index::Identity).new
        types_below(first.identity).each do |type|
          next unless loaded?(type, caller_path)
          chain = @types.ancestors(type)
          return chain if chain.is_a?(Unknown)

          shared << type if chain.includes?(second.identity)
        end
        applied = !first.arguments.empty? || !second.arguments.empty?
        if !shared.empty? && (applied || shared.any? { |type| generic_type?(type) })
          return Unknown.new(:ambiguous, "a generic type is both #{first} and #{second}")
        end

        shared.each { |type| @types.misplaced(type, caller_path).try { |unknown| return unknown } }
        topmost(shared).map { |type| TypeRef.new(type, Array(Resolution).new) }
      end

      def responds?(receiver : Resolved, name : String, caller_path : String?) : Bool
        found = named_on(receiver, name, caller_path)
        return !found.empty? unless receiver.is_a?(TypeRef) && @workspace.module?(receiver.identity)

        searched = levels(receiver.identity)
        found.any? { |entry| searched.includes?(entry.owner) }
      end

      def responding_below(
        receiver : TypeRef | MetaRef,
        name : String,
        caller_path : String?,
      ) : Array(Resolved) | Unknown
        found = Array(Resolved).new
        base = receiver.is_a?(MetaRef) ? receiver.of : receiver
        return found unless base.is_a?(TypeRef)

        responding = types_below(base.identity).select do |type|
          loaded?(type, caller_path) && responds?(like(receiver, type), name, caller_path)
        end
        if responding.any? { |type| generic_type?(type) }
          return Unknown.new(:ambiguous, "a generic type below #{receiver} has `#{name}`")
        end

        topmost(responding).each { |type| found << like(receiver, type) }
        found
      end

      def generic?(type : TypeRef) : Bool
        !type.arguments.empty? || generic_type?(type.identity)
      end

      def concrete_descendants(type : Index::Identity) : Array(Index::Identity)
        @concrete[type] ||= @descendants.of(type).reject { |below| abstract_class?(below) }
      end

      def defined_between?(below : Index::Identity, base : Index::Identity, name : String) : Bool
        chain = @types.ancestors(below)
        return true if chain.is_a?(Unknown)
        return true if @workspace.defines?(below, name)

        chain.each do |ancestor|
          return false if ancestor == base
          return true if @workspace.defines?(ancestor, name)
        end
        true
      end

      def abstract_class?(type : Index::Identity) : Bool
        return true if Builtins.abstract?(type)

        @workspace.namespaces(type).any? do |entry|
          entry.is_a?(Index::ClassNamespace) && entry.abstract_type
        end
      end

      def compatible?(entry : Index::Def, call : CallShape, receiver : Resolution? = nil) : Bool
        rejected_argument(entry, call, receiver: receiver).nil? &&
          names_fit?(entry, call, receiver)
      end

      def rejected_argument(
        entry : Index::Def,
        call : CallShape,
        admission : Admission = :overload,
        receiver : Resolution? = nil,
      ) : Rejected?
        return if call.types.all?(Unknown)

        positional = entry.parameters.select(&.kind.positional?)
        scope = parameter_scope(entry, receiver)
        splat = entry.parameters.find(&.kind.splat?)
        call.types.each_with_index do |argument, index|
          parameter = positional[index]? || splat
          restriction = parameter.try(&.restriction)
          next if argument.is_a?(Unknown) || !restriction.is_a?(Syntax::Type)

          expected = @types.resolve(restriction, scope)
          next if admits?(expected, argument, admission)
          next if admission.check? && argument.is_a?(UnionRef) && call.bound?(index) &&
                  admits_any?(expected, argument, admission)

          return Rejected.new(index, expected, argument)
        end
        nil
      end

      def shared_between?(entries : Array(Index::Def), call : CallShape) : Bool
        combinations = 1
        choices = call.types.map do |type|
          members = UnionRef.members_of(type)
          combinations *= members.size
          return true if combinations > SPLIT_LIMIT

          members
        end
        return false if combinations == 1

        Indexable.each_cartesian(choices) do |types|
          split = call.with_types(types)
          return false if entries.all? { |entry| rejected_argument(entry, split, :check) }
        end
        true
      end

      def lookup(receiver : Resolution, call : CallShape) : Array(Index::Def)
        found = case receiver
                in TypeRef          then instance_methods(receiver.identity, call, receiver)
                in ProgramRef       then instance_methods(receiver.identity, call)
                in MetaRef          then metaclass_methods(receiver, call)
                in UnionRef         then union_methods(receiver, call)
                in TypeVar, Unknown then Array(Index::Def).new
                end
        return found unless found.empty? && call.implicit?

        top_level(call)
      end

      def protected_from?(entry : Index::Def, caller : Index::Owner) : Bool
        definer = entry.owner
        return false if definer.is_a?(Index::TopLevel)
        return true if caller.is_a?(Index::TopLevel)
        return false if protected_access?(definer, caller)

        below = @descendants.of(caller)
        below += types_below(caller) if @workspace.module?(caller)
        below.none? { |type| protected_access?(definer, type) }
      end

      def missing(name : String, receiver : Resolution) : Unknown
        if receiver.is_a?(TypeRef)
          chain = @types.ancestors(receiver.identity)
          if chain.is_a?(Unknown) && chain.reason.ambiguous?
            return Unknown.new(:ambiguous, "`#{name}` may come from an include: #{chain.detail}")
          end
        end

        Unknown.new(:unresolved_name, "no `#{name}` on #{receiver}")
      end

      def candidates(receiver : Resolved) : Array(Index::Def)
        case receiver
        in TypeRef, ProgramRef then instance_candidates(receiver.identity)
        in MetaRef             then metaclass_candidates(receiver)
        in UnionRef            then union_candidates(receiver)
        in TypeVar             then instance_candidates(CoreType::Object.identity)
        end
      end

      def named_on(
        receiver : Resolved,
        name : String,
        caller_path : String? = nil,
      ) : Array(Index::Def)
        found = case receiver
                in TypeRef, ProgramRef then instance_named(receiver.identity, name)
                in MetaRef
                  of = receiver.owner
                  of ? metaclass_named(of, name, caller_path) : Array(Index::Def).new
                in UnionRef, TypeVar then Array(Index::Def).new
                end
        found.reject! { |entry| !own?(entry, caller_path) }
      end

      def shared_levels(types : Array(Index::Identity)) : SharedLevels
        shared = Set(Index::Identity).new
        classes = Set(Index::Identity).new
        extended = Array(Index::Identity).new
        constructed = Array(Index::Identity).new
        initializing = Set(Index::Identity).new
        types.each do |type|
          level = levels(type).find { |candidate| initializes?(candidate) }
          constructed << type if level.nil? || initializing.add?(level)
          shared.concat(levels(type))
          classes.concat(class_levels(type))
          each_extended(type) { |module_name| extended << module_name }
        end
        SharedLevels.new(shared, classes, extended.uniq!, constructed)
      end

      def named_in(
        shared : SharedLevels,
        name : String,
        kind : Index::Receiver,
        caller_path : String?,
      ) : Array(Index::Def)
        every = kind.instance? || Syntax::WellKnown::New.named?(name)
        searched = every ? shared.levels : shared.classes
        found = @workspace.named(name).select do |entry|
          entry.receiver == kind && searched.includes?(entry.owner)
        end
        if kind.metaclass?
          shared.extended.each { |module_name| found.concat(instance_named(module_name, name)) }
        end
        found.reject! { |entry| !own?(entry, caller_path) }
      end

      def constructors_of(
        shared : SharedLevels,
        caller_path : String?,
      ) : Array(Index::Def)
        found = Array(Index::Def).new
        shared.constructed.each { |type| found.concat(constructors(type, caller_path)) }
        found.reject! { |entry| !own?(entry, caller_path) }
      end

      def never_included?(type : Index::Identity) : Bool
        @workspace.module?(type) && types_below(type).empty?
      end

      def extends_itself?(type : Index::Identity) : Bool
        @workspace.mixins_of(type).any? do |mixin|
          mixin.kind.extend? && extended_module(mixin, type) == type
        end
      end

      def extended_elsewhere?(type : Index::Identity) : Bool
        found = false
        @workspace.each_mixin do |mixin|
          owner = mixin.owner
          next if found || !mixin.kind.extend? || owner == type || !owner.is_a?(Index::Identity)

          found = extended_module(mixin, owner) == type
        end
        found
      end

      def own?(entry : Index::Def, caller_path : String?) : Bool
        return true unless caller_path

        reachable?(entry, caller_path) && entry.visible_from?(caller_path)
      end

      def callable_from?(
        entry : Index::Def,
        call : Crystal::Call,
        context : Syntax::Context,
      ) : Bool
        return false unless own?(entry, context.path)

        obj = call.obj
        return true if obj.nil?
        return true if obj.is_a?(Crystal::Var) && Syntax::WellKnown::SelfName.named?(obj.name)

        return false if Syntax::WellKnown::Initialize.named?(entry.name)

        case entry.visibility
        in .public?    then true
        in .private?   then false
        in .protected? then !protected_from?(entry, context.owner)
        end
      end

      def readers(owner : Index::Identity, name : String) : Array(Index::Def)
        found = Array(Index::Def).new
        levels(owner).each do |level|
          @workspace.each_named(name, level) do |entry|
            found << entry if entry.receiver.instance? && entry.arity.accepts?(0)
          end
          return found unless found.empty?
        end
        found
      end

      def includers_of(type : Index::Identity) : Array(Index::Identity)
        includers = @includers ||= collect_includers
        includers[type]? || Array(Index::Identity).new
      end

      def levels(type : Index::Identity) : Array(Index::Identity)
        @levels[type] ||= compute_levels(type)
      end

      def class_levels(type : Index::Identity) : Array(Index::Identity)
        levels(type).select { |level| class_level?(level, type) }
      end

      def admits?(
        restriction : Resolution,
        argument : Resolved,
        admission : Admission = :overload,
      ) : Bool
        return true if argument.is_a?(TypeRef) && argument.is?(:no_return)

        if argument.is_a?(UnionRef)
          return argument.members.all? do |member|
            member.is_a?(Unknown) || admits?(restriction, member, admission)
          end
        end

        case restriction
        in Unknown, TypeVar then true
        in UnionRef
          restriction.members.any? do |member|
            member.is_a?(Unknown) || admits?(member, argument, admission)
          end
        in MetaRef    then admits_metaclass?(restriction, argument)
        in ProgramRef then false
        in TypeRef
          case argument
          in ProgramRef then ancestor?(argument.identity, restriction.identity)
          in TypeRef
            if related?(argument.identity, restriction.identity)
              return !admission.compares_arguments? || admits_arguments?(restriction, argument)
            end

            (!admission.type_argument? && autocast?(argument, restriction)) ||
              (admission.check? && widens?(argument, restriction)) ||
              (admission.check? && mixable?(argument.identity, restriction.identity)) ||
              (admission.reaches_subtypes? && possibly_below?(restriction, argument, admission))
          in UnionRef then false
          in MetaRef
            restriction.is?(:class) || restriction.is?(:object) || restriction.is?(:value) ||
              (@workspace.module?(restriction.identity) &&
                (admission.reaches_subtypes? || extends?(argument, restriction.identity)))
          in TypeVar then true
          end
        end
      end

      def expected_at(
        entry : Index::Def,
        slot : Syntax::Slot,
        receiver : Resolution,
      ) : Resolution | Index::Unrestricted | NoParameter
        parameter = parameter_at(entry, slot)
        return NoParameter.new unless parameter

        restriction = parameter.restriction
        return restriction if restriction.is_a?(Index::Unrestricted)

        owner = entry.owner
        owner_vars = owner.is_a?(Index::Identity) ? @types.type_vars_of(owner) : Array(String).new
        bindings = receiver_bindings(instance_of(receiver), owner)
        scope = Scope.new(owner, entry.free_vars + owner_vars, bindings, entry.path)
        @types.resolve(restriction, scope)
      end

      def instance_of(receiver : Resolution) : Resolution
        receiver.is_a?(MetaRef) ? receiver.of : receiver
      end

      def literal_fit(restriction : TypeRef, literal : TypeRef) : LiteralFit
        own = restriction.identity == literal.identity ||
              ancestor?(literal.identity, restriction.identity)
        return LiteralFit::Own if own

        casts_literal?(literal, restriction) ? LiteralFit::Cast : LiteralFit::Neither
      end

      def lookup_super(
        receiver : Resolved,
        owner : Index::Identity,
        call : CallShape,
      ) : Array(Index::Def)
        case receiver
        in TypeRef, ProgramRef
          first_level(receiver.identity, call, after: owner) do |entry|
            entry.receiver.instance? && call.accepts?(entry) && compatible?(entry, call)
          end
        in MetaRef
          of = receiver.owner
          return Array(Index::Def).new unless of

          first_level(of, call, after: owner) do |entry|
            entry.receiver.metaclass? && call.accepts?(entry) && compatible?(entry, call)
          end
        in UnionRef, TypeVar then Array(Index::Def).new
        end
      end

      private def accepting_each(receiver : Resolution, call : CallShape) : Array(Index::Def)
        leaves = construction_leaves(receiver, call)
        return lookup(receiver, call) unless leaves

        leaves.flat_map { |leaf| lookup(receiver, leaf) }.uniq!
      end

      private def members_of(call : CallShape) : Array(CallShape)
        leaf_count(call) > LEAF_LIMIT ? [call] : leaf_calls(call)
      end

      private def reached_by_subtypes(
        receiver : Resolution,
        call : CallShape,
      ) : Array(Index::Def)
        found = Array(Index::Def).new
        reach = reach_of(receiver)
        return found unless reach
        return found if narrower_within(reach, receiver, call, found).settled?

        if reach.metaclass
          extended_modules(reach.type).each do |extended|
            inner = Reach.new(extended, false)
            return found if narrower_within(inner, receiver, call, found).settled?
          end
        end
        return found unless call.implicit?

        found.concat(top_level(call)).concat(top_level_subtypes(call))
      end

      private def narrower_within(
        reach : Reach,
        receiver : Resolution,
        call : CallShape,
        found : Array(Index::Def),
      ) : Descent
        initialize = Syntax::WellKnown::Initialize.method_name
        constructing = constructing?(reach, call)
        levels(reach.type).each do |level|
          descent = narrower_at(level, reach, receiver, call, found)
          if constructing && @workspace.defines?(level, initialize)
            instance = Reach.new(reach.type, false)
            narrower_at(level, instance, receiver, initializer_call(call), found)
            return Descent::Settled
          end
          return descent if descent.settled?
        end
        Descent::Open
      end

      private def narrower_at(
        level : Index::Identity,
        reach : Reach,
        receiver : Resolution,
        call : CallShape,
        found : Array(Index::Def),
      ) : Descent
        descent = Descent::Open
        narrower = Array(Index::Def).new
        each_found(call.name, level, reach.type) do |entry|
          next unless reach.reaches?(entry) && own?(entry, call.caller_path)
          next unless call.accepts?(entry)

          if compatible?(entry, call, receiver)
            descent = Descent::Settled
          elsif rejected_argument(entry, call, :subtype, receiver).nil?
            narrower << entry
          end
        end
        found.concat(unredefined(narrower))
        descent
      end

      private def extended_modules(type : Index::Identity) : Array(Index::Identity)
        modules = Array(Index::Identity).new
        class_levels(type).each do |level|
          @workspace.mixins_of(level).reverse_each do |mixin|
            next unless mixin.kind.extend?

            extended_module(mixin, level).try { |extended| modules << extended }
          end
        end
        modules
      end

      private def subclasses(
        receiver : Resolution,
        caller_path : String?,
        & : Index::Identity -> Array(Index::Identity)
      ) : Array(Resolved)
        receivers = Array(Resolved).new
        base = receiver.is_a?(MetaRef) ? receiver.of : receiver
        return receivers unless base.is_a?(TypeRef) && base.arguments.empty?

        found = yield base.identity
        found.each do |descendant|
          next unless loaded?(descendant, caller_path)

          receivers << like(receiver, descendant)
        end
        receivers
      end

      private def protected_access?(definer : Index::Identity, caller : Index::Identity) : Bool
        root = root_of(definer)
        levels(caller).any? { |level| root_of(level) == root }
      end

      private def root_of(type : Index::Identity) : String
        type.name.partition("::")[0]
      end

      private def constructing?(reach : Reach, call : CallShape) : Bool
        reach.metaclass && Syntax::WellKnown::New.named?(call.name)
      end

      private def reach_of(receiver : Resolution) : Reach?
        case receiver
        in TypeRef, ProgramRef then Reach.new(receiver.identity, false)
        in MetaRef
          of = receiver.of
          of.is_a?(TypeRef) ? Reach.new(of.identity, true) : nil
        in UnionRef, TypeVar, Unknown then nil
        end
      end

      private def walk(
        reach : Reach,
        receiver : Resolution,
        call : CallShape,
        leaves : Array(CallShape),
      ) : Covering?
        uncovered = leaves.dup
        found = Array(Index::Def).new
        levels(reach.type).each do |level|
          at_level = Array(Index::Def).new
          each_found(call.name, level, reach.type) do |entry|
            next unless reach.reaches?(entry) && own?(entry, call.caller_path)
            next unless call.accepts?(entry)

            at_level << entry if leaves.any? { |leaf| compatible?(entry, leaf, receiver) }
          end
          next if at_level.empty?

          found.concat(unredefined(at_level))
          uncovered.reject! { |leaf| at_level.any? { |entry| compatible?(entry, leaf, receiver) } }
          break if uncovered.empty?
        end
        found.empty? ? nil : Covering.new(found, uncovered.empty?)
      end

      private def partial?(reach : Reach, receiver : Resolution, call : CallShape) : Bool
        indexes = splittable(call)
        return false if indexes.empty?

        levels(reach.type).each do |level|
          each_found(call.name, level, reach.type) do |entry|
            next unless reach.reaches?(entry) && call.accepts?(entry)

            return true if indexes.any? { |index| partially_admits?(entry, receiver, call, index) }
          end
        end
        false
      end

      private def partially_admits?(
        entry : Index::Def,
        receiver : Resolution,
        call : CallShape,
        index : Int32,
      ) : Bool
        union = call.types[index]
        return false unless union.is_a?(UnionRef)

        unknown = Unknown.new(:unsupported, "probe")
        probe = Array(Resolution).new(call.types.size) { unknown }
        probe[index] = union
        return false if compatible?(entry, call.with_types(probe), receiver)

        union.members.any? do |member|
          probe[index] = member
          compatible?(entry, call.with_types(probe), receiver)
        end
      end

      private def splittable(call : CallShape) : Array(Int32)
        indexes = Array(Int32).new
        call.types.each_with_index do |argument, index|
          indexes << index if argument.is_a?(UnionRef) && argument.members.none?(Unknown)
        end
        indexes
      end

      private def leaf_count(call : CallShape) : Int32
        count = 1
        splittable(call).each do |index|
          argument = call.types[index]
          count *= argument.members.size if argument.is_a?(UnionRef)
          return count if count > LEAF_LIMIT
        end
        count
      end

      private def leaf_calls(call : CallShape) : Array(CallShape)
        leaves = [call]
        splittable(call).each do |index|
          argument = call.types[index]
          next unless argument.is_a?(UnionRef)

          leaves = leaves.flat_map do |leaf|
            argument.members.map do |member|
              types = leaf.types.dup
              types[index] = member
              leaf.with_types(types)
            end
          end
        end
        leaves
      end

      private def diverge?(receiver : Resolution, calls : Array(CallShape)) : Bool
        first = lookup(receiver, calls[0])
        calls.each(within: 1..) do |call|
          return true unless same_defs?(first, lookup(receiver, call))
        end
        false
      end

      private def same_defs?(left : Array(Index::Def), right : Array(Index::Def)) : Bool
        return false unless left.size == right.size

        left.each_with_index do |entry, index|
          other = right[index]
          return false unless entry.path == other.path && entry.name_span == other.name_span
        end
        true
      end

      private def admits_any?(
        expected : Resolution,
        argument : UnionRef,
        admission : Admission,
      ) : Bool
        argument.members.any? do |member|
          member.is_a?(Unknown) || admits?(expected, member, admission)
        end
      end

      private def included_below?(type : Index::Identity, ancestor : Index::Identity) : Bool
        if @workspace.module?(type)
          return types_below(type).any? { |below| ancestor?(below, ancestor) }
        end

        @workspace.module?(ancestor) &&
          types_below(ancestor).any? { |below| descends?(below, type) }
      end

      private def mixable?(first : Index::Identity, second : Index::Identity) : Bool
        never_included?(first) || (@workspace.module?(first) && @workspace.module?(second))
      end

      private def separable?(call : CallShape) : Bool
        call.types.any? do |argument|
          subtyped?(argument) || (call.implicit? && argument.is_a?(UnionRef))
        end
      end

      private def subtyped?(argument : Resolution) : Bool
        case argument
        in TypeRef
          @descendants.extended?(argument.identity) || @workspace.module?(argument.identity)
        in UnionRef
          argument.members.any? { |member| subtyped?(member) }
        in MetaRef, ProgramRef, TypeVar, Unknown then false
        end
      end

      private def descends?(type : Index::Identity, ancestor : Index::Identity) : Bool
        chain = @types.ancestors(type)
        chain.is_a?(Array(Index::Identity)) && chain.includes?(ancestor)
      end

      private def generic_type?(type : Index::Identity) : Bool
        !@types.type_vars_of(type).empty?
      end

      private def directly_below(type : Index::Identity) : Array(Index::Identity)
        @workspace.module?(type) ? includers_of(type) : @descendants.of(type)
      end

      private def loaded?(type : Index::Identity, caller_path : String?) : Bool
        return true unless caller_path && @compiled.known?(caller_path)
        return true if @compiled.only_loose?(caller_path)

        @workspace.namespaces(type).any? { |entry| @compiled.shared?(caller_path, entry.path) }
      end

      private def loaded_for?(caller_path : String?, path : String) : Bool
        caller_path ? @compiled.loaded?(caller_path, path) : false
      end

      private def reachable?(entry : Index::Def, caller_path : String) : Bool
        return true if @compiled.loaded?(caller_path, entry.path)

        @compiled.only_loose?(caller_path) && !redefined_beside?(entry, caller_path)
      end

      private def redefined_beside?(entry : Index::Def, caller_path : String) : Bool
        @workspace.each_named(entry.name, entry.owner) do |other|
          next unless other.receiver == entry.receiver
          return true if @compiled.shared?(caller_path, other.path)
        end
        false
      end

      private def widens?(argument : TypeRef, restriction : TypeRef) : Bool
        from = argument.core
        to = restriction.core
        !from.nil? && !to.nil? && from.widens_to?(to)
      end

      private def parameter_at(entry : Index::Def, slot : Syntax::Slot) : Index::Parameter?
        case slot
        in Syntax::PositionalSlot
          entry.parameters.select(&.kind.positional?)[slot.index]? ||
            entry.parameters.find(&.kind.splat?)
        in Syntax::NamedSlot
          entry.parameters.find do |parameter|
            (parameter.kind.keyword? || parameter.kind.positional?) &&
              parameter.external_name == slot.name
          end || entry.parameters.find(&.kind.double_splat?)
        end
      end

      private def casts_literal?(literal : TypeRef, restriction : TypeRef) : Bool
        return true if autocast?(literal, restriction)

        from = literal.core
        to = restriction.core
        !from.nil? && !to.nil? && from.autocasts_to?(to)
      end

      private def related?(type : Index::Identity, ancestor : Index::Identity) : Bool
        type == ancestor || ancestor?(type, ancestor)
      end

      private def possibly_below?(
        restriction : TypeRef,
        argument : TypeRef,
        admission : Admission,
      ) : Bool
        unless descends?(restriction.identity, argument.identity)
          return included_below?(argument.identity, restriction.identity)
        end

        !admission.compares_arguments? || admits_arguments?(argument, restriction)
      end

      private def admits_arguments?(outer : TypeRef, inner : TypeRef) : Bool
        return true if outer.arguments.empty? || outer.variadic || outer.is?(:proc)

        given = @types.arguments_as(outer.identity, inner)
        if given.size != outer.arguments.size
          return !(outer.is?(:tuple) || outer.is?(:named_tuple)) || inner.bare || inner.variadic
        end
        return true if inner.variadic

        outer.arguments.each_with_index.all? do |wanted, index|
          position = outer.labelled? ? inner.labels.index(outer.labels[index]) : index
          position ? admits_argument?(wanted, given[position]) : false
        end
      end

      private def admits_argument?(wanted : Resolution, given : Resolution) : Bool
        return true if recursive?(wanted)

        case given
        in Unknown, TypeVar                       then true
        in TypeRef, UnionRef, MetaRef, ProgramRef then admits?(wanted, given, :type_argument)
        end
      end

      private def recursive?(type : Resolution) : Bool
        UnionRef.members_of(type).any? do |member|
          member.is_a?(TypeRef) && !@workspace.aliases(member.identity).empty?
        end
      end

      private def autocast?(argument : TypeRef, restriction : TypeRef) : Bool
        return false unless argument.is?(:symbol)

        @workspace.enum?(restriction.identity)
      end

      private def admits_metaclass?(restriction : MetaRef, argument : Resolved) : Bool
        case argument
        in MetaRef
          holds_class?(restriction.of, argument.of)
        in TypeVar              then true
        in TypeRef              then never_included?(argument.identity)
        in ProgramRef, UnionRef then false
        end
      end

      private def holds_class?(wanted : Resolution, given : Resolution) : Bool
        if given.is_a?(UnionRef)
          return given.members.all? { |member| holds_class?(wanted, member) }
        end

        case wanted
        in UnionRef            then wanted.members.any? { |member| holds_class?(member, given) }
        in TypeVar, Unknown    then true
        in MetaRef, ProgramRef then false
        in TypeRef
          return given.is_a?(TypeVar) || given.is_a?(Unknown) unless given.is_a?(TypeRef)

          related?(given.identity, wanted.identity) && admits_arguments?(wanted, given)
        end
      end

      private def extends?(type : MetaRef, wanted : Index::Identity) : Bool
        of = type.of
        return true unless of.is_a?(TypeRef)

        each_extended(of.identity) do |module_name|
          return true if module_name == wanted || ancestor?(module_name, wanted)
        end
        ancestor?(CoreType::Class.identity, wanted)
      end

      private def like(receiver : Resolution, type : Index::Identity) : Resolved
        instance = TypeRef.new(type, Array(Resolution).new)
        receiver.is_a?(MetaRef) ? MetaRef.new(instance) : instance
      end

      private def topmost(types : Array(Index::Identity)) : Array(Index::Identity)
        types.reject { |type| types.any? { |other| other != type && ancestor?(type, other) } }
      end

      private def ancestor?(type : Index::Identity, candidate : Index::Identity) : Bool
        chain = @types.ancestors(type)
        chain.is_a?(Unknown) || chain.includes?(candidate)
      end

      private def instance_methods(
        type : Index::Identity,
        call : CallShape,
        receiver : TypeRef? = nil,
      ) : Array(Index::Def)
        found = inherited_methods(type, call, receiver)
        found.empty? ? includer_methods(type, call) : found
      end

      private def inherited_methods(
        type : Index::Identity,
        call : CallShape,
        receiver : TypeRef? = nil,
      ) : Array(Index::Def)
        found = first_level(type, call) do |entry|
          entry.receiver.instance? && call.accepts?(entry) && compatible?(entry, call, receiver)
        end
        return found unless found.empty?

        first_level(type, call) { |entry| entry.receiver.instance? && call.accepts?(entry) }
      end

      private def unapplied(type : Index::Identity) : TypeRef
        TypeRef.new(type, Array(Resolution).new)
      end

      private def includer_methods(type : Index::Identity, call : CallShape) : Array(Index::Def)
        return Array(Index::Def).new if @including.includes?(type)
        return Array(Index::Def).new unless @workspace.module?(type)

        @including << type
        found = Array(Index::Def).new
        includers_of(type).each do |includer|
          found.concat(instance_methods(includer, call, unapplied(includer)))
        end
        @including.pop
        found.uniq!
      end

      private def compute_levels(type : Index::Identity) : Array(Index::Identity)
        chain = @types.ancestors(type)
        found = chain.is_a?(Unknown) ? [type] of Index::Identity : [type] + chain
        object = CoreType::Object.identity
        found << object if @workspace.module?(type) && !found.includes?(object)
        found
      end

      private def collect_includers : Hash(Index::Identity, Array(Index::Identity))
        collected = Hash(Index::Identity, Array(Index::Identity)).new
        @workspace.each_mixin do |mixin|
          next unless mixin.kind.include?
          target = mixin.target
          next unless target.is_a?(Syntax::Type)
          owner = mixin.owner
          next unless owner.is_a?(Index::Identity)

          scope = Scope.new(owner, @types.type_vars_of(owner)).at(mixin.path)
          resolved = @types.resolve_lexically(target, scope)
          next unless resolved.is_a?(TypeRef)

          found = collected[resolved.identity] ||= Array(Index::Identity).new
          found << owner unless found.includes?(owner)
        end
        collected
      end

      private def class_methods(
        type : Index::Identity,
        call : CallShape,
        receiver : MetaRef? = nil,
      ) : Array(Index::Def)
        return own_allocate(type, call) if primitive_allocate?(type, call)

        found = first_level(type, call) do |entry|
          entry.receiver.metaclass? && call.accepts?(entry) && compatible?(entry, call, receiver)
        end
        return alongside_initialize(type, call, found) unless found.empty?

        if Syntax::WellKnown::New.named?(call.name)
          constructor = initializer_call(call)
          constructed = instance_methods(type, constructor, unapplied(type))
          return constructed unless constructed.empty?

          implicit = default_constructor(type, call)
          return implicit unless implicit.empty?
        else
          extended = extended_methods(type, call)
          return extended unless extended.empty?
        end

        first_level(type, call) { |entry| entry.receiver.metaclass? && call.accepts?(entry) }
      end

      private def reached_by_member(receiver : UnionRef, call : CallShape) : Array(Index::Def)
        receiver.members.flat_map do |member|
          overloads(member, call).all
        end.uniq!
      end

      private def union_methods(receiver : UnionRef, call : CallShape) : Array(Index::Def)
        receiver.members.flat_map { |member| lookup(member, call) }.uniq!
      end

      private def union_candidates(receiver : UnionRef) : Array(Index::Def)
        receiver.members.flat_map do |member|
          member.is_a?(Resolved) ? candidates(member) : Array(Index::Def).new
        end
      end

      private def instance_candidates(type : Index::Identity) : Array(Index::Def)
        found = Array(Index::Def).new
        levels(type).each do |level|
          @workspace.defs_of(level).each { |entry| found << entry if entry.receiver.instance? }
        end
        found.concat(includers_candidates(type)) if found.empty?
        found
      end

      private def includers_candidates(type : Index::Identity) : Array(Index::Def)
        return Array(Index::Def).new unless @workspace.module?(type)

        includers_of(type).flat_map { |includer| instance_candidates(includer) }
      end

      private def metaclass_candidates(receiver : MetaRef) : Array(Index::Def)
        of = receiver.owner
        return instance_candidates(CoreType::Class.identity) unless of

        found = Array(Index::Def).new
        levels(of).each do |level|
          @workspace.defs_of(level).each do |entry|
            next unless entry.receiver.metaclass?

            found << entry if gives_class_method?(level, entry.name, of)
          end
          found.concat(extended_candidates(level)) if class_level?(level, of)
        end
        constructible(of, found) + found + instance_candidates(CoreType::Class.identity)
      end

      private def constructible(
        type : Index::Identity,
        declared : Array(Index::Def),
      ) : Array(Index::Def)
        return Array(Index::Def).new if @workspace.module?(type) || abstract_class?(type)

        written = declared.select { |entry| Syntax::WellKnown::New.named?(entry.name) }
        constructors(type, nil).compact_map do |entry|
          next (entry if written.empty?) unless entry.receiver.instance?
          next if written.any? { |other| same_parameters?(other, entry) }

          entry.copy_with(
            name: Syntax::WellKnown::New.method_name,
            receiver: Index::Receiver::Metaclass,
            return_type: Syntax::SelfType.new,
            visibility: entry.visibility.private? ? entry.visibility : Index::Visibility::Public,
          )
        end
      end

      private def same_parameters?(left : Index::Def, right : Index::Def) : Bool
        left.parameters.size == right.parameters.size &&
          left.parameters.zip(right.parameters).all? { |one, other| one.same_identity?(other) }
      end

      private def metaclass_methods(receiver : MetaRef, call : CallShape) : Array(Index::Def)
        of = receiver.owner
        return class_methods(CoreType::Object.identity, call) unless of

        found = class_methods(of, call, receiver)
        found.empty? ? instance_methods(CoreType::Class.identity, call) : found
      end

      private def top_level_subtypes(call : CallShape) : Array(Index::Def)
        reached = @workspace.named(call.name).select do |entry|
          entry.owner.is_a?(Index::TopLevel) && entry.visible_from?(call.caller_path) &&
            own?(entry, call.caller_path) && call.accepts?(entry) &&
            !compatible?(entry, call) && rejected_argument(entry, call, :subtype).nil?
        end
        unredefined(reached)
      end

      private def top_level(call : CallShape) : Array(Index::Def)
        candidates = @workspace.named(call.name).select do |entry|
          entry.owner.is_a?(Index::TopLevel) && entry.visible_from?(call.caller_path) &&
            own?(entry, call.caller_path) && call.accepts?(entry) && compatible?(entry, call)
        end
        own = candidates.reject(&.private_path.nil?)
        candidates = own unless own.empty?
        return most_specific(unredefined(candidates), call) unless candidates.empty?

        mixed_in_at_top_level(call)
      end

      private def mixed_in_at_top_level(call : CallShape) : Array(Index::Def)
        top_level_modules.flat_map { |included| inherited_methods(included, call) }.uniq!
      end

      private def default_constructor(type : Index::Identity, call : CallShape) : Array(Index::Def)
        return Array(Index::Def).new if call.given > 0 || call.block? || !call.named.empty?
        return Array(Index::Def).new unless Builtins.constructible?(type)

        searched = levels(type)
        initialize = Syntax::WellKnown::Initialize.method_name
        declared = @workspace.named(initialize).any? { |entry| searched.includes?(entry.owner) }
        return Array(Index::Def).new if declared

        caller_path = call.caller_path
        declared = @workspace.namespaces(type).select(Index::ClassNamespace)
        entry = declared.find { |candidate| loaded_for?(caller_path, candidate.path) }
        entry ||= declared.first?
        return Array(Index::Def).new unless entry

        [Index::Def.new(
          name: Syntax::WellKnown::New.method_name,
          owner: type,
          receiver: :metaclass,
          path: entry.path,
          name_span: entry.name_span,
          arity: Index::Arity.new(0, 0, false),
          parameters: Array(Index::Parameter).new,
          return_type: Syntax::SelfType.new,
          free_vars: Array(String).new,
          yields: false,
        )]
      end

      private def initializer_call(call : CallShape) : CallShape
        CallShape.new(
          Syntax::WellKnown::Initialize.method_name,
          call.given,
          call.block?,
          call.arguments,
          call.named,
        )
      end

      private def alongside_initialize(
        type : Index::Identity,
        call : CallShape,
        explicit : Array(Index::Def),
      ) : Array(Index::Def)
        return explicit unless Syntax::WellKnown::New.named?(call.name)

        constructor = initializer_call(call)
        constructed = instance_methods(type, constructor, unapplied(type))
        return explicit if constructed.empty?

        searched = levels(type)
        explicit_depth = depth_of(explicit, searched)
        constructed_depth = depth_of(constructed, searched)
        return constructed if constructed_depth < explicit_depth
        return explicit if explicit_depth < constructed_depth

        fitting = constructed.select { |entry| compatible?(entry, constructor) }
        most_specific(explicit + fitting, call)
      end

      private def depth_of(defs : Array(Index::Def), searched : Array(Index::Identity)) : Int32
        defs.min_of do |entry|
          owner = entry.owner
          owner.is_a?(Index::Identity) ? (searched.index(owner) || searched.size) : searched.size
        end
      end

      private def primitive_allocate?(type : Index::Identity, call : CallShape) : Bool
        Syntax::WellKnown::Allocate.named?(call.name) && !@workspace.module?(type)
      end

      private def own_allocate(type : Index::Identity, call : CallShape) : Array(Index::Def)
        first_level(type, call) do |entry|
          entry.receiver.metaclass? && entry.owner == type && call.accepts?(entry)
        end
      end

      private def extended_methods(type : Index::Identity, call : CallShape) : Array(Index::Def)
        return Array(Index::Def).new if primitive_allocate?(type, call)

        found = extended_pass(type, call, true)
        found.empty? ? extended_pass(type, call, false) : found
      end

      private def extended_pass(
        type : Index::Identity,
        call : CallShape,
        strict : Bool,
      ) : Array(Index::Def)
        class_levels(type).each do |level|
          found = extended_at(level, call, strict)
          return found unless found.empty?
        end
        Array(Index::Def).new
      end

      private def extended_declared(level : Index::Identity) : Index::MixinOrder::Declared
        @extended[level] ||= Index::MixinOrder.declared(@workspace.mixins_of(level), :extend)
      end

      private def extended_at(
        level : Index::Identity,
        call : CallShape,
        strict : Bool,
      ) : Array(Index::Def)
        declared = extended_declared(level)
        case declared
        in Array(Index::Mixin)          then first_extended(declared, level, call, strict)
        in Index::MixinOrder::Unordered then any_extended(level, call, strict)
        end
      end

      private def first_extended(
        declared : Array(Index::Mixin),
        level : Index::Identity,
        call : CallShape,
        strict : Bool,
      ) : Array(Index::Def)
        declared.reverse_each do |mixin|
          module_name = extended_module(mixin, level)
          next unless module_name

          found = extended_instance(module_name, call, strict)
          return found unless found.empty?
        end
        Array(Index::Def).new
      end

      private def any_extended(
        level : Index::Identity,
        call : CallShape,
        strict : Bool,
      ) : Array(Index::Def)
        found = Array(Index::Def).new
        @workspace.mixins_of(level).each do |mixin|
          next unless mixin.kind.extend?

          module_name = extended_module(mixin, level)
          found.concat(extended_instance(module_name, call, strict)) if module_name
        end
        found.uniq!
      end

      private def extended_instance(
        module_name : Index::Identity,
        call : CallShape,
        strict : Bool,
      ) : Array(Index::Def)
        return instance_methods(module_name, call) unless strict

        first_level(module_name, call) do |entry|
          entry.receiver.instance? && call.accepts?(entry) && compatible?(entry, call)
        end
      end

      private def extended_module(mixin : Index::Mixin, owner : Index::Identity) : Index::Identity?
        target = mixin.target
        return if target.is_a?(Syntax::TypeReader::Unsupported)
        return owner if target.is_a?(Syntax::SelfType)

        scope = Scope.new(owner, @types.type_vars_of(owner)).at(mixin.path)
        resolved = @types.resolve_lexically(target, scope)
        resolved.is_a?(TypeRef) ? resolved.identity : nil
      end

      private def first_level(
        type : Index::Identity,
        call : CallShape,
        after : Index::Identity? = nil,
        & : Index::Def -> Bool
      ) : Array(Index::Def)
        searched = levels(type)
        if after && (start = searched.index(after))
          searched = searched[(start + 1)..]
        end
        gathered = Array(Index::Def).new
        declared = Array(Index::Def).new
        passes_abstract = !@workspace.module?(type)
        undecided = call.types.any?(Unknown)
        searched.each do |level|
          found = Array(Index::Def).new
          each_found(call.name, level, type) do |entry|
            found << entry if own?(entry, call.caller_path) && yield entry
          end
          next if found.empty?

          if passes_abstract && found.all?(&.abstract_def)
            declared = found if declared.empty?
            next
          end

          found = unredefined(found)
          return most_specific(found, call) unless undecided

          gathered.concat(found)
        end
        gathered.empty? ? most_specific(unredefined(declared), call) : gathered
      end

      private def unredefined(found : Array(Index::Def)) : Array(Index::Def)
        return found if found.size < 2

        found.reject do |entry|
          found.any?(&.replaces?(entry))
        end
      end

      private def most_specific(found : Array(Index::Def), call : CallShape) : Array(Index::Def)
        return found if found.size < 2

        fixed = found.reject(&.arity.splat)
        found = fixed unless fixed.empty?
        found.reject do |entry|
          found.any? { |other| other != entry && stricter?(other, entry, call) }
        end
      end

      private def receiver_bindings(receiver : Resolution?, owner : Index::Owner) : Array(Binding)
        none = Array(Binding).new
        return none unless receiver.is_a?(TypeRef) && owner.is_a?(Index::Identity)
        return none if receiver.arguments.empty? && receiver.identity == owner

        bound = @types.bindings(receiver, owner)
        bound.is_a?(Unknown) ? none : bound
      end

      private def stricter?(candidate : Index::Def, other : Index::Def, call : CallShape) : Bool
        return false if candidate.yields != other.yields
        return true if fewer_keywords?(candidate, other) && covers?(candidate, call)

        left = candidate.parameters.select(&.kind.positional?)
        right = other.parameters.select(&.kind.positional?)
        return false unless left.size == right.size

        strictly = false
        left.each_with_index do |mine, index|
          theirs = right[index]
          strictness = Strictness.of(mine.restriction)
          return false if strictness < Strictness.of(theirs.restriction)
          if strictness == Strictness.of(theirs.restriction)
            next if mine.restriction == theirs.restriction
            return false unless narrows?(candidate, mine, other, theirs) && covers?(candidate, call)
          end
          return false if strictness.written? && !settled?(call.types[index]?)

          strictly = true
        end
        strictly
      end

      private def names_fit?(
        entry : Index::Def,
        call : CallShape,
        receiver : Resolution?,
      ) : Bool
        return true if call.named.empty?

        scope = parameter_scope(entry, receiver)
        call.named.all? do |given|
          parameter = entry.parameters.find(&.external_name.==(given.name))
          restriction = parameter.try(&.restriction)
          next true unless restriction.is_a?(Syntax::Type)

          expected = @types.resolve(restriction, scope)
          UnionRef.members_of(given.value).any? do |member|
            next true if member.is_a?(Unknown)

            admits?(expected, member, :subtype) || converts?(expected, member)
          end
        end
      end

      private def converts?(expected : Resolution, given : Resolution) : Bool
        return false unless given.is_a?(TypeRef)

        UnionRef.members_of(expected).any? do |member|
          member.is_a?(TypeRef) && casts_literal?(given, member)
        end
      end

      private def parameter_scope(entry : Index::Def, receiver : Resolution?) : Scope
        owner = entry.owner
        owner_vars = owner.is_a?(Index::Identity) ? @types.type_vars_of(owner) : Array(String).new
        bindings = receiver_bindings(receiver, owner)
        if receiver && entry.takes_self?
          bindings += [Binding.new("self", instance_of(receiver))]
        end
        Scope.new(owner, entry.free_vars + owner_vars, bindings, entry.path)
      end

      private def fewer_keywords?(candidate : Index::Def, other : Index::Def) : Bool
        candidate.parameters.empty? && other.parameters.any?(&.kind.keyword?)
      end

      private def covers?(candidate : Index::Def, call : CallShape) : Bool
        call.types.all? { |type| settled?(type) } && compatible?(candidate, call)
      end

      private def narrows?(
        candidate : Index::Def,
        mine : Index::Parameter,
        other : Index::Def,
        theirs : Index::Parameter,
      ) : Bool
        narrow = parameter_type(candidate, mine)
        wide = parameter_type(other, theirs)
        return false unless narrow && wide && narrow != wide

        narrower?(narrow, wide)
      end

      private def narrower?(narrow : Resolution, wide : Resolution) : Bool
        return false if narrow.is_a?(TypeVar) || narrow.is_a?(Unknown)
        return true if wide.is_a?(TypeVar)
        return narrow.members.all? { |member| within?(member, wide) } if narrow.is_a?(UnionRef)

        case wide
        in UnionRef                     then within?(narrow, wide)
        in Unknown, TypeVar, ProgramRef then false
        in MetaRef                      then narrow.is_a?(MetaRef) && narrower?(narrow.of, wide.of)
        in TypeRef
          case narrow
          in MetaRef    then wide.is?(:class)
          in TypeRef    then inherits?(narrow.identity, wide.identity)
          in ProgramRef then false
          end
        end
      end

      private def inherits?(type : Index::Identity, candidate : Index::Identity) : Bool
        chain = @types.ancestors(type)
        !chain.is_a?(Unknown) && chain.includes?(candidate)
      end

      private def within?(member : Resolution, wide : Resolution) : Bool
        UnionRef.members_of(wide).any? { |other| member == other || narrower?(member, other) }
      end

      private def parameter_type(entry : Index::Def, parameter : Index::Parameter) : Resolution?
        restriction = parameter.restriction
        return unless restriction.is_a?(Syntax::Type)

        @types.resolve(restriction, parameter_scope(entry, nil))
      end

      private def settled?(argument : Resolution?) : Bool
        case argument
        in Nil, Unknown, TypeVar        then false
        in UnionRef                     then argument.members.all? { |member| settled?(member) }
        in TypeRef, MetaRef, ProgramRef then true
        end
      end

      private def instance_named(type : Index::Identity, name : String) : Array(Index::Def)
        searched = levels(type)
        found = @workspace.named(name).select do |entry|
          entry.receiver.instance? && searched.includes?(entry.owner)
        end
        return found unless found.empty?
        return found if @including.includes?(type)
        return found unless @workspace.module?(type)

        @including << type
        includers_of(type).each { |includer| found.concat(instance_named(includer, name)) }
        @including.pop
        found.uniq!
      end

      private def macro_owners(type : Index::Identity) : Array(Index::Identity)
        searched = levels(type)
        owners = searched.dup
        searched.each do |level|
          @workspace.mixins_of(level).each do |mixin|
            next unless mixin.kind.extend?

            module_name = extended_module(mixin, level)
            owners.concat(levels(module_name)) if module_name
          end
        end
        owners.uniq!
      end

      private def metaclass_named(
        type : Index::Identity,
        name : String,
        caller_path : String? = nil,
      ) : Array(Index::Def)
        searched = Syntax::WellKnown::New.named?(name) ? levels(type) : class_levels(type)
        found = @workspace.named(name).select do |entry|
          entry.receiver.metaclass? && searched.includes?(entry.owner)
        end
        each_extended(type) { |module_name| found.concat(instance_named(module_name, name)) }
        found.concat(instance_named(CoreType::Class.identity, name))
        found.concat(constructors(type, caller_path)) if Syntax::WellKnown::New.named?(name)
        found.uniq!
      end

      private def each_extended(type : Index::Identity, & : Index::Identity ->) : Nil
        class_levels(type).each do |level|
          @workspace.mixins_of(level).each do |mixin|
            next unless mixin.kind.extend?

            module_name = extended_module(mixin, level)
            yield module_name if module_name
          end
        end
      end

      private def gives_class_method?(
        level : Index::Identity,
        name : String,
        type : Index::Identity,
      ) : Bool
        class_level?(level, type) || Syntax::WellKnown::New.named?(name)
      end

      private def class_level?(level : Index::Identity, type : Index::Identity) : Bool
        level == type || !@workspace.module?(level)
      end

      private def each_found(
        name : String,
        level : Index::Identity,
        type : Index::Identity,
        & : Index::Def ->
      ) : Nil
        @workspace.each_named(name, level) do |entry|
          next if entry.receiver.metaclass? && !gives_class_method?(level, name, type)

          yield entry
        end
      end

      private def initializes?(level : Index::Identity) : Bool
        @workspace.each_named(Syntax::WellKnown::Initialize.method_name, level) do |entry|
          return true if entry.receiver.instance?
        end
        false
      end

      private def constructors(type : Index::Identity, caller_path : String?) : Array(Index::Def)
        levels(type).each do |level|
          declared = Array(Index::Def).new
          @workspace.each_named(Syntax::WellKnown::Initialize.method_name, level) do |entry|
            declared << entry if entry.receiver.instance?
          end
          return declared unless declared.empty?
        end
        call = CallShape.new(Syntax::WellKnown::New.method_name, 0, false, caller_path: caller_path)
        default_constructor(type, call)
      end

      private def extended_candidates(level : Index::Identity) : Array(Index::Def)
        found = Array(Index::Def).new
        @workspace.mixins_of(level).each do |mixin|
          next unless mixin.kind.extend?

          module_name = extended_module(mixin, level)
          found.concat(instance_candidates(module_name)) if module_name
        end
        found
      end
    end
  end
end
