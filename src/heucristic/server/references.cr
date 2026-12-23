require "lsprotocol"
require "../index/workspace"
require "../index/entry"
require "../resolve/types"
require "../resolve/receiver"
require "../syntax/target"
require "../syntax/local_uses"
require "../syntax/well_known"
require "../syntax/instance_var_uses"
require "./uri"
require "./reach"

module Heucristic
  module Server
    class References
      record Callers, uses : Array(Index::CallUse), untyped : Int32, capped : Bool

      def initialize(
        @workspace : Index::Workspace,
        @types : Resolve::Types,
        @receiver : Resolve::Receiver,
      ) : Nil
      end

      def of_entries(entries : Array(Index::Entry)) : Array(LSProtocol::Location)
        found = of_defs(entries.select(Index::Def))
        found.concat(of_names(entries))
        variables = entries.select(Index::InstanceVar).map { |entry| {entry.name, entry.owner} }
        variables.uniq!.each { |name, owner| found.concat(of_instance_var(name, owner)) }
        found
      end

      def of_defs(entries : Array(Index::Def)) : Array(LSProtocol::Location)
        found = Array(LSProtocol::Location).new
        entries.map(&.name).uniq!.each do |name|
          @workspace.call_uses(name).each do |use|
            next unless reach(use, entries).reaches?

            add(found, use.sites, use.call.name_location, name.size)
          end
        end
        found
      end

      def callers(entries : Array(Index::Def), limit : Int32) : Callers
        found = Array(Index::CallUse).new
        untyped = 0
        entries.map(&.name).uniq!.each do |name|
          @workspace.call_uses(name).each do |use|
            return Callers.new(found, untyped, true) if found.size >= limit

            case reach(use, entries)
            in .reaches?   then found << use
            in .untyped?   then untyped += 1
            in .elsewhere? then nil
            end
          end
        end
        Callers.new(found, untyped, false)
      end

      def of_names(entries : Array(Index::Entry)) : Array(LSProtocol::Location)
        found = Array(LSProtocol::Location).new
        qualified = entries.compact_map { |entry| qualified_name(entry) }.uniq!
        qualified.each do |identity|
          last = identity.last
          @workspace.path_uses(last).each do |use|
            next unless names?(use, identity)

            add(found, use.sites, use.path.location, use.path.to_s.size)
          end
        end
        found
      end

      def of_local(
        target : Syntax::OnVar,
        tree : Crystal::ASTNode,
        text : Document::Text,
      ) : Array(Syntax::LocalUse)
        location = target.location
        return Array(Syntax::LocalUse).new unless location

        Syntax::LocalUses.of(tree, text, target.name, location)
      end

      def of_argument(
        target : Syntax::OnVar,
        declared : Crystal::Location,
      ) : Array(LSProtocol::Location)
        found = Array(LSProtocol::Location).new
        definition = target.context.def_node
        path = target.context.path
        return found unless definition && path

        argument = definition.args.find do |candidate|
          candidate.external_name == target.name && candidate.location == declared
        end
        return found unless argument

        entries = @workspace.defs_at(path, definition)
        entries.map { |entry| called_as(entry) }.uniq!.each do |name|
          @workspace.call_uses(name).each do |use|
            given = use.call.named_args.try(&.find(&.name.==(target.name)))
            next unless given && reach(use, entries).reaches?

            add(found, use.sites, given.location, target.name.size)
          end
        end
        found
      end

      def of_instance_var(name : String, owner : Index::Identity) : Array(LSProtocol::Location)
        found = Array(LSProtocol::Location).new
        @workspace.each_sites do |sites|
          Syntax::InstanceVarUses.of(
            sites.tree, sites.path, name, owner, @workspace.crystal_version
          ).each do |location|
            add(found, sites, location, name.size)
          end
        end
        found
      end

      private def called_as(entry : Index::Def) : String
        return entry.name unless Syntax::WellKnown::Initialize.named?(entry.name)

        Syntax::WellKnown::New.method_name
      end

      private def reach(use : Index::CallUse, entries : Array(Index::Def)) : Reach
        receiver = @receiver.of_call(use.call, use.context)
        if receiver.is_a?(Resolve::Unknown)
          arity = use.call.args.size
          return entries.any?(&.arity.accepts?(arity)) ? Reach::Untyped : Reach::Elsewhere
        end

        shape = @receiver.shape_of(use.call, use.context)
        reached = @receiver.implementations(receiver, shape).any? do |candidate|
          entries.any? do |entry|
            entry.path == candidate.path && entry.name_span == candidate.name_span
          end
        end
        reached ? Reach::Reaches : Reach::Elsewhere
      end

      private def names?(use : Index::PathUse, identity : Index::Identity) : Bool
        scope = Resolve::Scope.of(use.context)
        located = @types.locate_any(Syntax::Named.new(use.path.names, use.path.global?), scope)
        located == identity
      end

      private def qualified_name(entry : Index::Entry) : Index::Identity?
        case entry
        in Index::Namespace, Index::Alias, Index::Constant then entry.identity
        in Index::Def, Index::InstanceVar                  then nil
        end
      end

      private def add(
        found : Array(LSProtocol::Location),
        sites : Index::Sites,
        location : Crystal::Location?,
        size : Int32,
      ) : Nil
        return unless location

        span = sites.text.span_at(location, size)
        return unless span

        uri = URI.parse(Uri.from_path(sites.path))
        found << LSProtocol::Location.new(range: span.to_range, uri: uri)
      end
    end
  end
end
