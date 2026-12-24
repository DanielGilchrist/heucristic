require "compiler/crystal/syntax"
require "../index/call_use"
require "../index/def"
require "../index/workspace"
require "../syntax/well_known"
require "./caller_place"
require "./methods"
require "./owned_by"
require "./resolution"

module Heucristic
  module Resolve
    class Passed
      record Unseen

      def initialize(
        @workspace : Index::Workspace,
        @methods : Methods,
        @receiver : Receiver,
      ) : Nil
      end

      def to(
        parameter : Crystal::Arg,
        definition : Crystal::Def,
        path : String,
        place : CallerPlace,
      ) : Array(Resolution) | Unseen
        entries = @workspace.defs_at(path, definition)
        index = definition.args.index(&.same?(parameter))
        return Unseen.new if entries.empty? || index.nil? || definition.splat_index
        return Unseen.new if called_elsewhere?(definition.name, entries)

        owned = OwnedBy.new(@methods, @workspace, entries)
        found = Array(Resolution).new
        @workspace.call_uses(called_as(definition.name)).each do |use|
          next unless place.holds?(use.context, definition)

          reached = reaches?(use, entries, owned)
          return Unseen.new if reached.is_a?(Unknown)
          next unless reached

          given = argument(use, parameter, index)
          return Unseen.new if given.is_a?(Unknown)

          type = @receiver.typed(given, use.context)
          return Unseen.new if type.is_a?(Unknown)

          found << type
        end
        found
      end

      private def called_elsewhere?(name : String, entries : Array(Index::Def)) : Bool
        return true if redefined?(name, entries) || overridden?(name, entries)
        return false if Syntax::WellKnown::Initialize.named?(name)

        entries.any? { |entry| overrides_library?(entry) }
      end

      private def redefined?(name : String, entries : Array(Index::Def)) : Bool
        @workspace.call_uses(Syntax::WellKnown::PreviousDef.method_name).any? do |use|
          use.context.def_node.try(&.name) == name &&
            entries.any? { |entry| entry.owner == use.context.owner }
        end
      end

      private def overridden?(name : String, entries : Array(Index::Def)) : Bool
        @workspace.call_uses(Syntax::WellKnown::Super.method_name).any? do |use|
          next false unless use.context.def_node.try(&.name) == name

          among?(@receiver.super_targets(use.call, use.context), entries)
        end
      end

      private def overrides_library?(entry : Index::Def) : Bool
        owner = entry.owner
        return false unless owner.is_a?(Index::Identity)

        @methods.levels(owner).any? do |level|
          @workspace.defs_of(level).any? do |other|
            other.name == entry.name && @workspace.sites(other.path).nil?
          end
        end
      end

      private def called_as(name : String) : String
        Syntax::WellKnown::Initialize.named?(name) ? Syntax::WellKnown::New.method_name : name
      end

      private def reaches?(
        use : Index::CallUse,
        entries : Array(Index::Def),
        owned : OwnedBy,
      ) : Bool | Unknown
        receiver = @receiver.of_call(use.call, use.context)
        if receiver.is_a?(Unknown)
          return false if use.call.obj.is_a?(Crystal::Path | Crystal::Generic)

          return entries.any?(&.arity.accepts?(use.call.args.size)) ? receiver : false
        end
        return false unless owned.reachable?(use.call, receiver)

        shape = @receiver.shape_of(use.call, use.context)
        among?(@receiver.implementations(receiver, shape), entries)
      end

      private def among?(candidates : Array(Index::Def), entries : Array(Index::Def)) : Bool
        candidates.any? do |candidate|
          entries.any? do |entry|
            entry.path == candidate.path && entry.name_span == candidate.name_span
          end
        end
      end

      private def argument(
        use : Index::CallUse,
        parameter : Crystal::Arg,
        index : Int32,
      ) : Crystal::ASTNode | Unknown
        call = use.call
        if call.args.any? { |given| given.is_a?(Crystal::Splat | Crystal::DoubleSplat) }
          return Unknown.new(:splatted, "the call passes a splat")
        end

        named = call.named_args.try(&.find(&.name.==(parameter.external_name)))
        given = named.try(&.value) || call.args[index]?
        given || parameter.default_value ||
          Unknown.new(:no_annotation, "the call leaves out #{parameter.name}")
      end
    end
  end
end
