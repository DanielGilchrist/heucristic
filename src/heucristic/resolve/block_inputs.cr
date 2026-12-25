require "compiler/crystal/syntax"
require "../core_type"
require "../index/def"
require "../index/shims"
require "../syntax/type"
require "../syntax/yield_sites"
require "./binding"
require "./labelled_yield"
require "./memos"
require "./methods"
require "./resolution"
require "./scope"
require "./typer"
require "./types"
require "./unions"
require "./visit"

module Heucristic
  module Resolve
    class BlockInputs
      module Typer
        include Resolve::Typer

        abstract def scope_of(
          entry : Index::Def,
          receiver : Resolved,
          arguments : Array(Resolution),
          site : Receiver::Site,
        ) : Scope | Unknown

        abstract def call_on(receiver : Resolved, shape : Methods::CallShape) : Resolution
      end

      INDEX = "[]"

      record Unpacked, parameter_index : Int32, path : Array(Int32), target : Crystal::Var

      record Parameter, index : Int32, location : Crystal::Location?

      record NotIntroduced

      alias Introduced = Parameter | Unpacked

      private record Stated, entry : Index::Def, block : Syntax::Proc do
        def accumulates? : Bool
          output = block.output
          output.is_a?(Syntax::Named) && output.names.size == 1 &&
            entry.free_vars.includes?(output.names[0]) && block.inputs.includes?(output)
        end
      end

      private record Located, path : Array(Int32), target : Crystal::Var

      private def self.unpacked_position(block : Crystal::Block, name : String) : Unpacked?
        block.unpacks.try &.each do |index, targets|
          found = locate(targets, name)
          return Unpacked.new(index, found.path, found.target) if found
        end
        nil
      end

      def self.introduced(block : Crystal::Block, name : String) : Introduced | NotIntroduced
        index = block.args.index(&.name.==(name))
        return Parameter.new(index, block.args[index].location) if index

        unpacked_position(block, name) || NotIntroduced.new
      end

      def self.binds?(block : Crystal::Block, name : String) : Bool
        !introduced(block, name).is_a?(NotIntroduced)
      end

      def self.collected(block : Crystal::Block, index : Int32, name : String) : Unknown?
        splat = block.splat_index
        return unless splat && index >= splat

        Unknown.new(
          :splatted, "`#{name}` depends on how many values the block's splat parameter collects"
        )
      end

      private def self.locate(targets : Crystal::Expressions, name : String) : Located?
        targets.expressions.each_with_index do |target, position|
          if target.is_a?(Crystal::Var) && target.name == name
            return Located.new([position], target)
          end
          next unless target.is_a?(Crystal::Expressions)

          inner = locate(target, name)
          return Located.new([position] + inner.path, inner.target) if inner
        end
        nil
      end

      def initialize(
        @types : Types,
        @methods : Methods,
        @shims : Index::Shims,
        @unions : Unions,
        @memos : Memos,
        @typer : Typer,
      ) : Nil
      end

      def remembered(call : Crystal::Call, index : Int32) : Resolution?
        @memos.block_inputs[{call.object_id, index}]?
      end

      def remember(call : Crystal::Call, index : Int32, input : Resolution) : Nil
        @memos.block_inputs[{call.object_id, index}] = input
      end

      def of(
        receiver : Resolved,
        shape : Methods::CallShape,
        index : Int32,
        parameters : Int32,
        site : Receiver::Site,
      ) : Resolution
        if receiver.is_a?(UnionRef)
          per_member = Array(Resolution).new(receiver.members.size)
          receiver.members.each do |member|
            per_member << if member.is_a?(Unknown)
              member
            else
              of(member, shape, index, parameters, site)
            end
          end
          return @unions.union(per_member)
        end

        defs = @methods.lookup(receiver, shape)
        if defs.empty? && !@methods.virtual_lookup(receiver, shape).empty?
          virtual = @methods.virtual_receivers(receiver, shape.caller_path)
          inputs = virtual.map { |below| of(below, shape, index, parameters, site) }
          return @unions.union(inputs)
        end
        return @methods.missing(shape.name, receiver) if defs.empty?

        inputs = Array(Resolution).new(defs.size)
        defs.each do |entry|
          inputs << for_def(entry, receiver, shape.types, index, parameters, site)
        end
        @unions.union(inputs)
      end

      def restriction_of(entry : Index::Def) : Syntax::Proc?
        stated(entry).try(&.block)
      end

      def shimmed?(entry : Index::Def) : Bool
        shim = @shims.find(entry)
        return false unless shim

        shim.same?(entry) || !block_restriction(entry).is_a?(Syntax::Proc)
      end

      def unpacked_element(input : Resolution, path : Array(Int32), name : String) : Resolution
        path.reduce(input) { |current, position| unpacked_member(current, position, name) }
      end

      def bind_unpacked(
        input : Resolution,
        targets : Crystal::Expressions,
        locals : Array(Binding),
        anchor : Binding::Anchor,
      ) : Nil
        targets.expressions.each_with_index do |target, position|
          if target.is_a?(Crystal::Var)
            member = unpacked_member(input, position, target.name)
            locals << Binding.new(target.name, member, anchor)
          end
          next unless target.is_a?(Crystal::Expressions)

          member = unpacked_member(input, position, "a nested unpacking")
          bind_unpacked(member, target, locals, anchor)
        end
      end

      def splatted(inputs : Array(Resolution), block : Crystal::Block) : Array(Resolution)
        return inputs unless inputs.size == 1 && block.args.size > 1

        elements = Array(Resolution).new(block.args.size)
        block.args.size.times do |index|
          element = tuple_element(inputs[0], index)
          return inputs unless element

          elements << element
        end
        elements
      end

      private def unpacked_member(input : Resolution, position : Int32, name : String) : Resolution
        case input
        in Unknown then input
        in UnionRef
          members = input.members.map { |member| unpacked_member(member, position, name) }
          @unions.union(members)
        in TypeRef
          return indexed_member(input, position, name) unless input.fixed_tuple?

          input.arguments[position]? || Unknown.new(
            :unsupported, "#{name} unpacks past the tuple's size"
          )
        in MetaRef, TypeVar, ProgramRef
          Unknown.new(:unsupported, "#{name} unpacks a #{input}, which is not indexable")
        end
      end

      private def indexed_member(input : TypeRef, position : Int32, name : String) : Resolution
        shape = Methods::CallShape.of_types(INDEX, [TypeRef.of(:int32)] of Resolution, false)
        found = @typer.call_on(input, shape)
        return found unless found.is_a?(Unknown) && found.reason.unresolved_name?

        Unknown.new(:unsupported, "#{name} unpacks a #{input}, which is not indexable")
      end

      private def for_def(
        entry : Index::Def,
        receiver : Resolved,
        arguments : Array(Resolution),
        index : Int32,
        parameters : Int32,
        site : Receiver::Site,
      ) : Resolution
        proc_input = proc_block_input(entry, receiver, index)
        return proc_input if proc_input

        stated = stated(entry)
        restriction = stated.try(&.block)
        if stated.nil? || restriction.nil? || restriction.inputs.empty?
          return named_input(entry, receiver, arguments, index, parameters) ||
            yielded(entry, index, receiver, arguments, parameters)
        end

        seen = stated.accumulates? ? site : Receiver::Site::NONE
        scope = @typer.scope_of(stated.entry, receiver, arguments, seen)
        return scope if scope.is_a?(Unknown)

        if restriction.inputs.size == 1 && parameters > 1
          yielded = @types.resolve(restriction.inputs[0], scope)
          element = tuple_element(yielded, index)
          return element if element
        end
        input = restriction.inputs[index]?
        return Unknown.new(:no_annotation, "#{entry.qualified} yields fewer values") unless input

        @types.resolve(input, scope)
      end

      private def named_input(
        entry : Index::Def,
        receiver : Resolved,
        arguments : Array(Resolution),
        index : Int32,
        parameters : Int32,
      ) : Resolution?
        restriction = block_restriction(entry)
        return if restriction.nil? || restriction.is_a?(Syntax::Proc)

        scope = @typer.scope_of(entry, receiver, arguments, Receiver::Site::NONE)
        return if scope.is_a?(Unknown)

        proc = @types.resolve(restriction, scope)
        return unless proc.is_a?(TypeRef) && proc.is?(:proc) && proc.arguments.size > 1

        if proc.arguments.size == 2 && parameters > 1
          element = tuple_element(proc.arguments[0], index)
          return element if element
        end
        return unless index < proc.arguments.size - 1

        proc.arguments[index]
      end

      private def tuple_element(yielded : Resolution, index : Int32) : Resolution?
        if yielded.is_a?(TypeRef) && yielded.fixed_tuple?
          return yielded.arguments[index]?
        end
        return unless yielded.is_a?(UnionRef)

        elements = yielded.members.map do |member|
          return unless member.is_a?(TypeRef) && member.fixed_tuple?

          member.arguments[index]? || return
        end
        @unions.union(elements)
      end

      private def yielded(
        entry : Index::Def,
        index : Int32,
        receiver : Resolved,
        arguments : Array(Resolution),
        parameters : Int32,
      ) : Resolution
        definition = entry.node
        unless definition
          return Unknown.new(:no_annotation, "#{entry.qualified} does not state what it yields")
        end

        owner = entry.owner
        enclosing = owner.is_a?(Index::Identity) ? [owner] : Array(Index::Identity).new
        owner_vars = owner.is_a?(Index::Identity) ? @types.type_vars_of(owner) : Array(String).new
        type_vars = entry.free_vars + owner_vars
        sites = Syntax::YieldSites.in(
          definition, enclosing, type_vars, entry.path, @types.crystal_version
        )
        if sites.empty? && entry.macro_body
          labelled = LabelledYield.of(entry)
          return labelled_input(labelled, receiver, index, parameters) if labelled

          return Unknown.new(:macro, "#{entry.qualified} yields only inside macro code")
        end
        if sites.empty?
          return Unknown.new(:no_annotation, "#{entry.qualified} never yields")
        end

        values = Array(Resolution).new(sites.size)
        visiting = Array(Visit){DefVisit.of(entry)}
        sites.each do |site|
          frame = Frame.new(site.context, Array(Binding).new, visiting)
          exps = site.node.exps
          if exps.size == 1 && parameters > 1 && !exps[0].is_a?(Crystal::Splat)
            packed = @typer.type_of(exps[0], frame)
            if packed.is_a?(TypeRef) && packed.fixed_tuple? && (element = packed.arguments[index]?)
              values << element
              next
            end
          end
          value = yielded_value(exps, index, frame)
          unless value
            return Unknown.new(:no_annotation, "#{entry.qualified} yields fewer values")
          end
          values << value
        end
        scope = @typer.scope_of(entry, receiver, arguments, Receiver::Site::NONE)
        scope.is_a?(Unknown) ? @unions.union(values) : @unions.rebind(@unions.union(values), scope)
      end

      private def labelled_input(
        yields : LabelledYield,
        receiver : Resolved,
        index : Int32,
        parameters : Int32,
      ) : Resolution
        inputs = case yields
                 in .key?           then [TypeRef.of(:symbol)] of Resolution
                 in .value?         then [labelled_value(receiver)]
                 in .key_and_value? then [TypeRef.of(:symbol), labelled_value(receiver)]
                 in .pair?
                   pair = [TypeRef.of(:symbol), labelled_value(receiver)]
                   parameters > 1 ? pair : [TypeRef.of(:tuple, pair)] of Resolution
                 end
        inputs[index]? || Unknown.new(:no_annotation, "#{receiver} yields fewer values")
      end

      private def labelled_value(receiver : Resolved) : Resolution
        if receiver.is_a?(TypeRef) && receiver.labelled?
          return @unions.union(receiver.arguments)
        end

        Unknown.new(:no_annotation, "#{receiver} does not state what it holds")
      end

      private def yielded_value(
        expressions : Array(Crystal::ASTNode),
        index : Int32,
        frame : Frame,
      ) : Resolution?
        position = 0
        expressions.each do |expression|
          unless expression.is_a?(Crystal::Splat)
            return @typer.type_of(expression, frame) if position == index

            position += 1
            next
          end

          spread = @typer.type_of(expression.exp, frame)
          return unsized(expression, spread) unless spread.is_a?(TypeRef) && spread.fixed_tuple?

          element = spread.arguments[index - position]?
          return element if element

          position += spread.arguments.size
        end
        nil
      end

      private def unsized(splat : Crystal::Splat, spread : Resolution) : Unknown
        return spread if spread.is_a?(Unknown)

        Unknown.new(:splatted, "`#{splat}` spreads #{spread}, whose size is not known")
      end

      private def proc_block_input(
        entry : Index::Def,
        receiver : Resolved,
        index : Int32,
      ) : Resolution?
        return unless receiver.is_a?(MetaRef)

        proc = receiver.of
        return unless proc.is_a?(TypeRef) && proc.is?(:proc) && proc.arguments.size > index + 1

        return unless block_restriction(entry).is_a?(Syntax::SelfType)

        proc.arguments[index]
      end

      private def stated(entry : Index::Def) : Stated?
        restriction = block_restriction(entry)
        return Stated.new(entry, restriction) if restriction.is_a?(Syntax::Proc)

        shim = @shims.find(entry)
        return unless shim

        shimmed = block_restriction(shim)
        shimmed.is_a?(Syntax::Proc) ? Stated.new(shim, shimmed) : nil
      end

      private def block_restriction(entry : Index::Def) : Index::Restriction?
        entry.parameters.find(&.kind.block?).try(&.restriction)
      end
    end
  end
end
