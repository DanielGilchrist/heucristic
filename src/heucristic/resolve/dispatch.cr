require "compiler/crystal/syntax"
require "../index/def"
require "../index/macro_hook"
require "../index/shims"
require "../index/workspace"
require "../syntax/type"
require "./binding"
require "./methods"
require "./resolution"
require "./typer"
require "./unions"
require "./visit"

module Heucristic
  module Resolve
    class Dispatch
      module Typer
        include Resolve::Typer

        abstract def return_type(
          entry : Index::Def,
          receiver : Resolved,
          arguments : Array(Resolution),
          site : Receiver::Site,
        ) : Resolution

        abstract def reaches_overrides?(site : Receiver::Site) : Bool
      end

      record Locus, path : String, line : UInt32

      record DefinitionKey, loci : Array(Locus) do
        def self.of(defs : Array(Index::Def)) : DefinitionKey
          new(defs.map { |entry| Locus.new(entry.path, entry.name_span.start_line) })
        end
      end

      def initialize(
        @workspace : Index::Workspace,
        @methods : Methods,
        @shims : Index::Shims,
        @unions : Unions,
        @typer : Typer,
      ) : Nil
      end

      def result(
        receiver : Resolved,
        call : Methods::CallShape,
        site : Receiver::Site = Receiver::Site::NONE,
      ) : Resolution
        if receiver.is_a?(UnionRef)
          members = receiver.members.map do |member|
            member.is_a?(Unknown) ? member : result(member, call, site)
          end
          return @unions.union(members)
        end

        if receiver.is_a?(TypeVar)
          return Unknown.new(
            :free_variable,
            "#{receiver} is a type variable and `#{call.name}` depends on its instantiation",
          )
        end
        return receiver if receiver.is_a?(TypeRef) && receiver.is?(:no_return)
        if receiver.is_a?(MetaRef) && call.name == "|"
          other = call.types[0]?
          if other.is_a?(MetaRef)
            joined = @unions.union([receiver.of, other.of] of Resolution)
            return @unions.metaclass_of(joined)
          end
        end

        defs = @methods.lookup(receiver, call)
        if defs.empty? && receiver.is_a?(MetaRef) && (variable = receiver.of).is_a?(TypeVar)
          return Unknown.new(
            :free_variable,
            "#{variable} is a type variable and `#{call.name}` depends on its instantiation",
          )
        end
        if defs.empty? && (forwarded = missing_forward(receiver, call, site))
          return forwarded
        end
        if defs.empty? && (allocated = @methods.allocated(receiver, call))
          return allocated
        end
        return virtual(receiver, call, site) if defs.empty?

        leaves = @methods.construction_leaves(receiver, call)
        return across_constructions(receiver, leaves, call, site) if leaves

        overloads = @methods.overloads(receiver, call, defs)
        direct = across(overloads, receiver, call, site)
        through_subclasses(overloads.all, direct, receiver, call, site)
      end

      def forwarded_receiver(receiver : Resolved) : Resolution?
        handler = missing_handler(receiver)
        forward_receiver(handler, Array(Visit){DefVisit.of(handler)}) if handler
      end

      def overridden?(
        below : Resolved,
        receiver : TypeRef | MetaRef,
        call : Methods::CallShape,
      ) : Bool
        return true unless below.is_a?(TypeRef) && receiver.is_a?(TypeRef)

        @methods.defined_between?(below.identity, receiver.identity, call.name)
      end

      private def across_constructions(
        receiver : Resolved,
        leaves : Array(Methods::CallShape),
        call : Methods::CallShape,
        site : Receiver::Site,
      ) : Resolution
        results = leaves.map { |leaf| result(receiver, leaf, site) }.uniq!
        return results[0] if results.size == 1

        Unknown.new(
          :ambiguous, "`#{call.name}` reaches different constructors per argument member"
        )
      end

      private def missing_forward(
        receiver : Resolved,
        call : Methods::CallShape,
        site : Receiver::Site,
      ) : Resolution?
        handler = missing_handler(receiver)
        return unless handler
        visit = DefVisit.of(handler)
        return visit.cycle if site.visiting.includes?(visit)

        visiting = site.visiting + [visit]
        delegate = forward_receiver(handler, visiting)
        return delegate if delegate.is_a?(Unknown)

        result(delegate, call, Receiver::Site.new(site.block, site.frame.with_visiting(visiting)))
      end

      private def missing_handler(receiver : Resolved) : Index::Def?
        return unless receiver.is_a?(TypeRef) || receiver.is_a?(ProgramRef)

        levels = @methods.levels(receiver.identity)
        @workspace.named(Index::MacroHook::MethodMissing.macro_name).find do |entry|
          owner = entry.owner
          !entry.forwards_to.nil? && owner.is_a?(Index::Identity) && levels.includes?(owner)
        end
      end

      private def forward_receiver(handler : Index::Def, visiting : Array(Visit)) : Resolution
        target = handler.forwards_to
        return Unknown.new(:unresolved_name, handler.qualified) unless target

        owner = handler.owner
        enclosing = owner.is_a?(Index::Identity) ? [owner] : Array(Index::Identity).new
        context = Syntax::Context.new(enclosing, Array(String).new, nil, handler.path, true)
        @typer.type_of(target, Frame.new(context, Array(Binding).new, visiting))
      end

      private def virtual(
        receiver : Resolved,
        call : Methods::CallShape,
        site : Receiver::Site,
      ) : Resolution
        concrete = @methods.virtual_receivers(receiver, call.caller_path)
        if concrete.empty?
          return @methods.missing(call.name, receiver)
        end

        results = Array(Resolution).new(concrete.size)
        concrete.each do |below|
          if @methods.lookup(below, call).empty?
            return Unknown.new(
              :unresolved_name, "no `#{call.name}` on #{below}, a subclass of #{receiver}"
            )
          end
          results << result(below, call, site)
        end
        @unions.union(results)
      end

      private def across(
        overloads : Methods::Overloads,
        receiver : Resolved,
        call : Methods::CallShape,
        site : Receiver::Site,
      ) : Resolution
        accepted = accepting(overloads, receiver, call, site)
        return accepted if overloads.narrower.empty?

        results = [accepted]
        overloads.narrower.each do |entry|
          results << @typer.return_type(entry, receiver, call.types, site)
        end
        @unions.union(results)
      end

      private def accepting(
        overloads : Methods::Overloads,
        receiver : Resolved,
        call : Methods::CallShape,
        site : Receiver::Site,
      ) : Resolution
        defs = overloads.accepting
        cover = overloads.cover
        results = Array(Resolution).new(defs.size)
        defs.each { |entry| results << @typer.return_type(entry, receiver, call.types, site) }
        if cover
          return @unions.union(results) if cover.complete

          return Unknown.new(
            :unresolved_name, "no overload of `#{call.name}` accepts every member of its arguments"
          )
        end

        distinct = results.uniq
        return distinct[0] if distinct.size == 1
        if call.types.empty? && !call.block?
          annotated = distinct.reject do |candidate|
            candidate.is_a?(Unknown) && candidate.reason.no_annotation?
          end
          return annotated[0] if annotated.size == 1
        end
        module_receiver = receiver.is_a?(TypeRef) && @workspace.module?(receiver.identity)
        return @unions.union(results) if module_receiver

        Unknown.new(:ambiguous, "#{defs.size} overloads of `#{call.name}` do not agree on a type")
      end

      private def through_subclasses(
        defs : Array(Index::Def),
        direct : Resolution,
        receiver : Resolved,
        call : Methods::CallShape,
        site : Receiver::Site,
      ) : Resolution
        return direct if receiver.is_a?(MetaRef) && site.class_reach.exact?
        return direct unless receiver.is_a?(TypeRef) || receiver.is_a?(MetaRef)

        includes = receiver.is_a?(TypeRef) && @workspace.module?(receiver.identity)
        concrete = if includes && receiver.is_a?(TypeRef)
                     concrete_includers(receiver, call.caller_path)
                   else
                     @methods.dispatched_subclasses(receiver, call.caller_path)
                   end
        return direct if concrete.empty?

        key = DispatchVisit.new(receiver, call.name, call.given)
        return key.cycle if site.visiting.includes?(key)

        virtual_only = if includes && receiver.is_a?(TypeRef)
                         !@methods.extends_itself?(receiver.identity)
                       else
                         defs.all?(&.abstract_def)
                       end
        return direct unless virtual_only || @typer.reaches_overrides?(site)

        selfish = includes || defs.any? { |entry| self_typed?(entry) }
        results = Array(Resolution).new
        results << direct unless virtual_only
        seen = Set(DefinitionKey).new
        seen << DefinitionKey.of(defs) unless virtual_only
        inner = site.copy_with(frame: site.frame.visited(key))
        concrete.each do |below|
          unless selfish || overridden?(below, receiver, call)
            results << direct if seen.add?(DefinitionKey.of(defs))
            next
          end

          below_overloads = @methods.overloads(below, call, @methods.lookup(below, call))
          below_defs = below_overloads.all
          next if below_defs.all?(&.abstract_def)

          returns_self = selfish || below_defs.any? { |entry| self_typed?(entry) }
          next unless returns_self || seen.add?(DefinitionKey.of(below_defs))

          outcome = across(below_overloads, below, call, inner)
          next if outcome == key.cycle

          results << outcome
        end
        return direct if results.empty?

        reached = @unions.union(results)
        reached.is_a?(Unknown) && direct.is_a?(Unknown) ? direct : reached
      end

      private def concrete_includers(
        receiver : TypeRef,
        caller_path : String?,
      ) : Array(Resolved)
        return Array(Resolved).new if @methods.generic?(receiver)

        @methods.concrete_includers(receiver, caller_path)
      end

      private def self_typed?(entry : Index::Def) : Bool
        restriction = entry.return_type
        shim = @shims.find(entry)
        restriction = shim.return_type if shim && restriction.is_a?(Index::Unrestricted)
        restriction.is_a?(Syntax::Type) && Syntax::SelfType.within?(restriction)
      end
    end
  end
end
