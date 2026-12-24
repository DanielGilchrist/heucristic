require "lsprotocol"
require "../index/workspace"
require "../index/entry"
require "../resolve/methods"
require "../resolve/owned_by"
require "../resolve/types"
require "../resolve/receiver"
require "../syntax/target"
require "../syntax/field_macro"
require "../syntax/local_uses"
require "../syntax/macro_paths"
require "../syntax/macro_words"
require "../syntax/method_mentions"
require "../syntax/parameter_name"
require "../syntax/well_known"
require "../syntax/unfolded"
require "../syntax/variable_places"
require "./extent"
require "./located"
require "./placed_use"
require "./reach"
require "./uri"
require "./variable_mentions"

module Heucristic
  module Server
    class References
      record Arguments,
        certain : Array(LSProtocol::Location),
        unsure : Array(LSProtocol::Location) do
        def self.none : Arguments
          new(Array(LSProtocol::Location).new, Array(LSProtocol::Location).new)
        end

        def concat(other : Arguments) : Nil
          certain.concat(other.certain)
          unsure.concat(other.unsure)
        end
      end

      alias Reached = Hash(UInt64, Array(Index::Def) | Resolve::Unknown)

      @remembered : Reached?

      record Callers, uses : Array(Index::CallUse), untyped : Int32, capped : Bool

      def initialize(
        @workspace : Index::Workspace,
        @types : Resolve::Types,
        @methods : Resolve::Methods,
        @receiver : Resolve::Receiver,
      ) : Nil
        @mentions = VariableMentions.new(@workspace)
        @remembered = nil
      end

      def remembering(& : -> T) : T forall T
        @remembered = Reached.new
        yield
      ensure
        @remembered = nil
      end

      def of_entries(
        entries : Array(Index::Entry),
        extent : Extent,
      ) : Array(LSProtocol::Location)
        found = of_defs(entries.select(Index::Def), extent)
        found.concat(of_names(entries, extent))
        variables = entries.select(Index::InstanceVar).map { |entry| {entry.name, entry.owner} }
        variables.uniq!.each { |name, owner| found.concat(assigned_or_read(name, owner, extent)) }
        found
      end

      def of_defs(entries : Array(Index::Def), extent : Extent) : Array(LSProtocol::Location)
        found = Array(LSProtocol::Location).new
        owned = owned_by(entries)
        each_use(entries) do |use|
          next unless extent.covers?(use.sites.path) && reach(use, entries, owned).reaches?

          add(found, use.sites, use.call.name_location, use.call.name.size)
        end
        entries.map(&.name).uniq!.each { |name| fields(entries, name, extent, found) }
        found
      end

      def untyped_calls(
        entries : Array(Index::Def),
        & : String -> Bool
      ) : Array(LSProtocol::Location)
        found = Array(LSProtocol::Location).new
        owned = owned_by(entries)
        entries.map(&.name).uniq!.each do |name|
          @workspace.call_uses(name).each do |use|
            next unless yield(use.sites.path) && reach(use, entries, owned).untyped?

            add(found, use.sites, use.call.name_location, name.size)
          end
        end
        found
      end

      def reached_with(entries : Array(Index::Def)) : Array(Index::Def)
        found = Array(Index::Def).new
        owned = owned_by(entries)
        entries.map(&.name).uniq!.each do |name|
          @workspace.call_uses(name).each do |use|
            defs = reached(use, owned)
            next if defs.is_a?(Resolve::Unknown) || !defs.any? { |entry| among?(entry, entries) }

            defs.each { |entry| found << entry unless among?(entry, entries) }
          end
        end
        found.uniq!
      end

      def macro_arguments(
        entries : Array(Index::Def),
        & : String -> Bool
      ) : Array(LSProtocol::Location)
        found = Array(LSProtocol::Location).new
        entries.map(&.name).uniq!.each do |name|
          @workspace.call_uses(name).each do |use|
            next unless use.context.def_node.nil? && use.call.obj.nil?

            parent = use.context.ancestors[-2]?
            next unless parent.is_a?(Crystal::Call) && parent.args.any?(&.same?(use.call))
            next unless @workspace.macros(parent.name).any? { |entry| yield entry.path }

            add(found, use.sites, use.call.name_location, name.size)
          end
        end
        found
      end

      def mentions_of(
        entries : Array(Index::Def),
        & : String -> Bool
      ) : Array(LSProtocol::Location)
        found = Array(LSProtocol::Location).new
        names = entries.map(&.name).uniq!
        @workspace.each_sites do |sites|
          source = sites.text.source
          next unless source.includes?("responds_to?") || source.includes?("->")
          next unless yield(sites.path) && names.any? { |name| source.includes?(name) }

          Syntax::MethodMentions.of(sites.tree, names).each do |location|
            add(found, sites, location, 1)
          end
        end
        found
      end

      def callers(entries : Array(Index::Def), limit : Int32) : Callers
        found = Array(Index::CallUse).new
        untyped = 0
        owned = owned_by(entries)
        each_use(entries) do |use|
          return Callers.new(found, untyped, true) if found.size >= limit

          case reach(use, entries, owned)
          in .reaches?   then found << use
          in .untyped?   then untyped += 1
          in .elsewhere? then nil
          end
        end
        Callers.new(found, untyped, false)
      end

      def of_names(
        entries : Array(Index::Entry),
        extent : Extent,
      ) : Array(LSProtocol::Location)
        found = Array(LSProtocol::Location).new
        qualified = entries.compact_map { |entry| qualified_name(entry) }.uniq!
        qualified.each do |identity|
          each_path_use(identity.last, extent) do |use|
            next unless names?(use, identity)

            add(found, use.sites, use.location, use.name.size)
          end
        end
        found
      end

      def hidden_by(
        old : Index::Identity,
        renamed : Index::Identity,
      ) : Index::Identity?
        each_path_use(old.last, Everywhere.new) do |use|
          next unless names?(use, old)

          scope = Resolve::Scope.of(use.context)
          names = use.named[...-1] << renamed.last
          if names.size == 1 && scope.type_vars.includes?(renamed.last)
            return renamed
          end

          nearer = nearest(names, use, scope, renamed)
          return nearer if nearer && nearer != renamed
        end
        each_path_use(renamed.last, Everywhere.new) do |use|
          scope = Resolve::Scope.of(use.context)
          current = @types.locate_at(use.syntax, use.path, use.context)
          next if current.is_a?(Resolve::Unknown)

          return current if nearest(use.named, use, scope, renamed) == renamed
        end
        nil
      end

      def of_local(target : Syntax::OnVar, located : Located) : Array(PlacedUse)
        local_uses(target, located).compact_map do |use|
          sigils = sigils_at(use.location, located.text).size
          bare = Syntax::VariableUse.new(after(use.location, sigils), use.access)
          placed(bare, located.path, located.text, target.name.size)
        end
      end

      def local_mentions(
        target : Syntax::OnVar,
        located : Located,
      ) : Array(LSProtocol::Location)
        found = Array(LSProtocol::Location).new
        definition = target.context.def_node
        within = definition ? Document::Region.of(definition) : nil
        pattern = Syntax::MacroWords.local(target.name)
        points = Array(Document::Point).new
        Syntax::MacroRegions.of(located.tree).each do |conditional|
          next if within.is_a?(Document::Region) && !within.includes?(conditional.region.first)

          points.concat(Syntax::MacroWords.of(conditional.node, located.text, pattern))
        end
        return found if points.empty?

        tree = Syntax::Unfolded.of(located.tree, located.text, target.name).tree
        variables = Syntax::VariablePlaces.in(tree)
        points.each do |point|
          next if variables.includes?(point)

          place(located.path, located.text, point, target.name.size).try do |location|
            found << location
          end
        end
        found
      end

      def macro_mentions(
        defs : Array(Index::Def),
        variables : Array(String),
        types : Array(Index::Identity),
        & : String -> Bool
      ) : Array(LSProtocol::Location)
        found = Array(LSProtocol::Location).new
        defs.map(&.name.rchop('=')).uniq!.each do |name|
          pattern = Syntax::MacroWords.called(name)
          words(name, pattern, found) { |path| yield path }
        end
        variables.uniq.each do |name|
          pattern = Syntax::MacroWords.variable(name)
          words(name, pattern, found) { |path| yield path }
        end
        types.map(&.last).uniq!.each do |name|
          pattern = Syntax::MacroWords.constant(name)
          words(name, pattern, found) { |path| yield path }
        end
        found
      end

      def assigned_by(target : Syntax::OnVar, located : Located) : String?
        sigils = declared_parameters(target, located).max_of? do |location|
          sigils_at(location, located.text)
        end
        "#{sigils}#{target.name}" if sigils && !sigils.empty?
      end

      def declared_parameters(
        target : Syntax::OnVar,
        located : Located,
      ) : Array(Crystal::Location)
        local_uses(target, located).select(&.access.declaration?).map(&.location)
      end

      def of_argument(
        definition : Crystal::Def,
        path : String,
        name : String,
        declared : Crystal::Location,
        extent : Extent,
      ) : Arguments
        argument = definition.args.find do |candidate|
          candidate.external_name == name && candidate.location == declared
        end
        return Arguments.none unless argument

        named_arguments(@workspace.defs_at(path, definition), name, extent)
      end

      def named_arguments(
        entries : Array(Index::Def),
        name : String,
        extent : Extent,
      ) : Arguments
        found = Arguments.none
        entries.map { |entry| called_as(entry) }.uniq!.each do |called|
          @workspace.call_uses(called).each do |use|
            next unless extent.covers?(use.sites.path)

            given = use.call.named_args.try(&.find(&.name.==(name)))
            next unless given

            defs = reached(use)
            if defs.is_a?(Resolve::Unknown)
              add(found.unsure, use.sites, given.location, name.size)
            elsif defs.any? { |entry| among?(entry, entries) }
              certain = defs.all? { |entry| among?(entry, entries) }
              place = certain ? found.certain : found.unsure
              add(place, use.sites, given.location, name.size)
            end
          end
        end
        found
      end

      def of_instance_var(
        name : String,
        owner : Index::Identity,
        extent : Extent,
      ) : Array(PlacedUse)
        found = Array(PlacedUse).new
        each_shared(name, owner, extent) do |sites, use|
          placed(use, sites.path, sites.text, name.size).try { |location| found << location }
        end
        found
      end

      def arguments_of(
        name : String,
        owner : Index::Identity,
        extent : Extent,
      ) : Arguments
        found = Arguments.none
        parameter = name.lstrip('@')
        each_shared(name, owner, extent) do |sites, use|
          next unless use.access.write?

          sites.defs.each do |site|
            found.concat(of_argument(site.node, sites.path, parameter, use.location, extent))
          end
        end
        found
      end

      def parameter_reads(
        name : String,
        owner : Index::Identity,
        extent : Extent,
      ) : Array(LSProtocol::Location)
        found = Array(LSProtocol::Location).new
        parameter = name.lstrip('@')
        each_shared(name, owner, extent) do |sites, use|
          next unless use.access.write?

          sites.defs.each do |site|
            declares = site.node.args.any? do |argument|
              argument.name == parameter &&
                Syntax::ParameterName.location(argument, sites.text) == use.location
            end
            next unless declares

            tree = Syntax::Unfolded.of(sites.tree, sites.text, parameter).tree
            Syntax::LocalUses.of(tree, sites.text, parameter, use.location).each do |read|
              next if read.access.declaration?

              add(found, sites, read.location, parameter.size)
            end
          end
        end
        found
      end

      def assigned_or_read(
        name : String,
        owner : Index::Identity,
        extent : Extent,
      ) : Array(LSProtocol::Location)
        uses = of_instance_var(name, owner, extent).reject(&.access.declaration?)
        uses.map(&.location)
      end

      def owners_sharing(name : String, owner : Index::Identity) : Set(Index::Identity)
        sharing(name, owner, @mentions.of(name, Everywhere.new))
      end

      private def each_path_use(
        name : String,
        extent : Extent,
        & : Index::PathUse ->
      ) : Nil
        @workspace.path_uses(name).each { |use| yield use if extent.covers?(use.sites.path) }
        @workspace.each_sites do |sites|
          next unless extent.covers?(sites.path) && has_macros?(sites, name)

          Syntax::MacroPaths.of(
            sites.tree, sites.text, sites.path, name, @workspace.crystal_version
          ).each do |site|
            Index::PathUse.each_of(sites, site) { |use| yield use if use.name == name }
          end
        end
      end

      private def has_macros?(sites : Index::Sites, name : String) : Bool
        source = sites.text.source
        return false unless source.includes?(name)

        source.includes?("{%") || source.includes?("{{") || source.includes?("macro ")
      end

      private def words(
        name : String,
        pattern : Regex,
        found : Array(LSProtocol::Location),
        & : String -> Bool
      ) : Nil
        understood = Set({String, Document::Point}).new
        @workspace.call_uses(name).each do |use|
          next if reached(use).is_a?(Resolve::Unknown)

          use.call.name_location.try { |start| understand(understood, use.sites.path, start) }
        end
        each_path_use(name, Everywhere.new) do |use|
          next if @types.locate_at(use.syntax, use.path, use.context).is_a?(Resolve::Unknown)

          use.location.try { |start| understand(understood, use.sites.path, start) }
        end
        if name.starts_with?('@')
          @mentions.of(name, Everywhere.new).each do |mention|
            understand(understood, mention.sites.path, mention.owned.use.location)
          end
        end
        @workspace.each_sites do |sites|
          next unless has_macros?(sites, name) && yield(sites.path)

          points = Syntax::MacroWords.of(sites.tree, sites.text, pattern)
          next if points.empty?

          tree = Syntax::Unfolded.of(sites.tree, sites.text, name).tree
          variables = Syntax::VariablePlaces.in(tree)
          points.each do |point|
            next if variables.includes?(point) || understood.includes?({sites.path, point})

            place(sites.path, sites.text, point, name.size).try { |location| found << location }
          end
        end
      end

      private def understand(
        places : Set({String, Document::Point}),
        path : String,
        location : Crystal::Location,
      ) : Nil
        places << {path, Document::Point.from(location)}
      end

      private def place(
        path : String,
        text : Document::Text,
        point : Document::Point,
        size : Int32,
      ) : LSProtocol::Location?
        span = text.span(point, point.advance(size))
        return unless span.is_a?(Document::Span)

        LSProtocol::Location.new(range: span.to_range, uri: URI.parse(Uri.from_path(path)))
      end

      private def fields(
        entries : Array(Index::Def),
        name : String,
        extent : Extent,
        found : Array(LSProtocol::Location),
      ) : Nil
        Syntax::FieldMacro::NAMES.each do |macro_name|
          @workspace.call_uses(macro_name).each do |use|
            next unless extent.covers?(use.sites.path) && reads?(use, name, entries)

            Syntax::FieldMacro.fields(use.call, name).each do |start|
              location = Crystal::Location.new(use.sites.path, start.line, start.column)
              add(found, use.sites, location, name.size)
            end
          end
        end
      end

      private def reads?(
        use : Index::CallUse,
        name : String,
        entries : Array(Index::Def),
      ) : Bool
        owner = use.context.owner
        return false unless owner.is_a?(Index::Identity)

        @methods.readers(owner, name).any? { |entry| among?(entry, entries) }
      end

      private def nearest(
        names : Array(String),
        use : Index::PathUse,
        scope : Resolve::Scope,
        renamed : Index::Identity,
      ) : Index::Identity?
        candidates = @types.candidates(Syntax::Named.new(names, use.path.global?), scope)
        candidates.find { |candidate| candidate == renamed || @types.declared?(candidate) }
      end

      private def each_shared(
        name : String,
        owner : Index::Identity,
        extent : Extent,
        & : Index::Sites, Syntax::VariableUse ->
      ) : Nil
        mentions = @mentions.of(name, extent)
        sharing = sharing(name, owner, mentions)
        mentions.each do |mention|
          yield mention.sites, mention.owned.use if sharing.includes?(mention.owned.owner)
        end
      end

      private def sharing(
        name : String,
        owner : Index::Identity,
        mentions : Array(VariableMentions::Mention),
      ) : Set(Index::Identity)
        others = mentions.map(&.owned.owner)
        others.concat(accessor_owners(name)).uniq!
        found = Set{owner}
        pending = [owner]
        while (type = pending.pop?)
          others.each do |other|
            next if found.includes?(other)
            next unless inherits?(other, type) || inherits?(type, other)

            found << other
            pending << other
          end
        end
        found
      end

      private def accessor_owners(name : String) : Array(Index::Identity)
        found = Array(Index::Identity).new
        receiver = name.starts_with?("@@") ? Index::Receiver::Metaclass : Index::Receiver::Instance
        base = name.lstrip('@')
        {base, "#{base}?", "#{base}="}.each do |spelling|
          @workspace.named(spelling).each do |entry|
            owner = entry.owner
            next unless entry.origin.property? && entry.receiver == receiver

            found << owner if owner.is_a?(Index::Identity)
          end
        end
        found
      end

      private def inherits?(type : Index::Identity, from : Index::Identity) : Bool
        chain = @types.ancestors(type)
        chain.is_a?(Array) && chain.includes?(from)
      end

      private def local_uses(
        target : Syntax::OnVar,
        located : Located,
      ) : Array(Syntax::VariableUse)
        location = target.location
        return Array(Syntax::VariableUse).new unless location

        tree = Syntax::Unfolded.of(located.tree, located.text, target.name).tree
        Syntax::LocalUses.of(tree, located.text, target.name, location)
      end

      private def placed(
        use : Syntax::VariableUse,
        path : String,
        text : Document::Text,
        size : Int32,
      ) : PlacedUse?
        span = text.span_at(use.location, size)
        return unless span

        location = LSProtocol::Location.new(
          range: span.to_range, uri: URI.parse(Uri.from_path(path))
        )
        PlacedUse.new(location, use.access)
      end

      private def sigils_at(location : Crystal::Location, text : Document::Text) : String
        line = text.line?(location.line_number - 1)
        written = line.try(&.[(location.column_number - 1)..]?) || ""
        written[0, written.size - written.lstrip('@').size]
      end

      private def after(location : Crystal::Location, count : Int32) : Crystal::Location
        Crystal::Location.new(
          location.filename, location.line_number, location.column_number + count
        )
      end

      private def called_as(entry : Index::Def) : String
        return entry.name unless Syntax::WellKnown::Initialize.named?(entry.name)

        Syntax::WellKnown::New.method_name
      end

      private def each_use(entries : Array(Index::Def), & : Index::CallUse ->) : Nil
        names = entries.flat_map { |entry| {entry.name, called_as(entry)}.to_a }
        names.uniq!.each { |name| @workspace.call_uses(name).each { |use| yield use } }
      end

      private def owned_by(entries : Array(Index::Def)) : Resolve::OwnedBy
        Resolve::OwnedBy.new(@methods, @workspace, entries)
      end

      private def reach(
        use : Index::CallUse,
        entries : Array(Index::Def),
        owned : Resolve::OwnedBy,
      ) : Reach
        defs = reached(use, owned)
        if defs.is_a?(Resolve::Unknown)
          arity = use.call.args.size
          return entries.any?(&.arity.accepts?(arity)) ? Reach::Untyped : Reach::Elsewhere
        end

        defs.any? { |entry| among?(entry, entries) } ? Reach::Reaches : Reach::Elsewhere
      end

      private def reached(
        use : Index::CallUse,
        owned : Resolve::OwnedBy,
      ) : Array(Index::Def) | Resolve::Unknown
        remembered(use) do |receiver|
          return Array(Index::Def).new unless owned.reachable?(use.call, receiver)
        end
      end

      private def reached(use : Index::CallUse) : Array(Index::Def) | Resolve::Unknown
        remembered(use) { nil }
      end

      private def remembered(
        use : Index::CallUse,
        & : Resolve::Resolved ->
      ) : Array(Index::Def) | Resolve::Unknown
        remembered = @remembered
        known = remembered.try(&.[use.call.object_id]?)
        return known if known

        receiver = @receiver.of_call(use.call, use.context)
        unless receiver.is_a?(Resolve::Unknown)
          yield receiver
          shape = @receiver.shape_of(use.call, use.context)
          receiver = @receiver.implementations(receiver, shape)
        end
        remembered[use.call.object_id] = receiver if remembered
        receiver
      end

      private def among?(candidate : Index::Def, entries : Array(Index::Def)) : Bool
        entries.any? do |entry|
          entry.path == candidate.path && entry.name_span == candidate.name_span
        end
      end

      private def names?(use : Index::PathUse, identity : Index::Identity) : Bool
        located = @types.locate_at(use.syntax, use.path, use.context)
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
