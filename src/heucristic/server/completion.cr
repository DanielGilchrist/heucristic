require "lsprotocol"
require "../document/text"
require "../index/workspace"
require "../index/collector"
require "../resolve/receiver"
require "../resolve/methods"
require "../resolve/types"
require "../syntax"
require "../syntax/cursor"
require "../syntax/well_known"
require "../syntax/defined_variables"
require "../requires"
require "./resolver_caches"

module Heucristic
  module Server
    class Completion
      PLACEHOLDER      = "zzheucristic"
      PATH_PLACEHOLDER = "Zzheucristic"

      record Request,
        text : Document::Text,
        offset : Int32,
        path : String,
        source_paths : Array(String)

      record Slot, call : Crystal::Call, position : Int32
      record TypeChild, name : String, kind : LSProtocol::CompletionItemKind
      record ConstantChild, name : String, entry : Index::Constant

      alias Child = TypeChild | ConstantChild

      UNKNOWN = "(unknown)"

      REQUIRE_PREFIX = /\A\s*require\s+"([^"]*)\z/

      def initialize(
        @workspace : Index::Workspace,
        @types : Resolve::Types,
        @methods : Resolve::Methods,
        @receiver : Resolve::Receiver,
        @caches : ResolverCaches,
      ) : Nil
      end

      def complete(request : Request) : Array(LSProtocol::CompletionItem)
        @receiver.focus(request.path)
        source = request.text.source
        required = require_string(source, request.offset)
        return requires(request, required) if required

        start = word_start(source, request.offset)
        prefix = source.byte_slice(start, request.offset - start)
        before = start > 0 ? source.to_slice[start - 1].chr : ' '
        constant = before == ':' || prefix[0]?.try(&.uppercase?) || false
        placeholder = constant ? PATH_PLACEHOLDER : PLACEHOLDER
        probe = request.text.splice(start, request.offset, placeholder)
        parsed = Syntax.recover(probe.source, request.path)
        return Array(LSProtocol::CompletionItem).new if parsed.is_a?(Syntax::Broken)
        tree = parsed.is_a?(Syntax::Recovered) ? parsed.tree : parsed

        changed = @workspace.update(Index::Collector.collect(
          request.path, probe, tree, @workspace.crystal_version
        ))
        @caches.invalidate if changed
        point = probe.point_at(start)
        return Array(LSProtocol::CompletionItem).new if point.is_a?(Document::OutOfRange)

        target = Syntax::Cursor.find(
          tree, point, request.path, @workspace.crystal_version, probe
        )
        items = case target
                in Syntax::OnCall        then calls(target, prefix)
                in Syntax::OnPath        then paths(target, prefix)
                in Syntax::OnInstanceVar then instance_vars(target, prefix, request, start)
                in Syntax::OnDef,
                   Syntax::OnVar,
                   Syntax::OnLiteral,
                   Syntax::OnAutocast,
                   Syntax::OnRequire,
                   Syntax::NoTarget
                  Array(LSProtocol::CompletionItem).new
                end
        items.uniq! { |item| {item.label, item.label_details.try(&.detail)} }
        items.reject!(&.label.starts_with?("__"))
        ranked = Array(LSProtocol::CompletionItem).new(items.size)
        items.each_with_index do |item, index|
          ranked << LSProtocol::CompletionItem.new(
            label: item.label,
            kind: item.kind,
            detail: item.detail,
            label_details: item.label_details,
            insert_text: item.insert_text,
            insert_text_format: item.insert_text_format,
            text_edit: item.text_edit,
            sort_text: "#{item.label[0].alphanumeric? ? 0 : 1}#{index.to_s.rjust(5, '0')}",
          )
        end
        ranked
      end

      private def require_string(source : String, offset : Int32) : String?
        bytes = source.to_slice
        line_start = offset
        while line_start > 0 && bytes[line_start - 1] != '\n'.ord
          line_start -= 1
        end
        before = source.byte_slice(line_start, offset - line_start)
        before.match(REQUIRE_PREFIX).try(&.[1])
      end

      private def requires(request : Request, partial : String) : Array(LSProtocol::CompletionItem)
        tail = partial[(partial.rindex('/').try(&.+(1)) || 0)..]
        start = request.text.point_at(request.offset - tail.bytesize)
        finish = request.text.point_at(request.offset)
        items = Array(LSProtocol::CompletionItem).new
        return items if start.is_a?(Document::OutOfRange) || finish.is_a?(Document::OutOfRange)

        span = request.text.span(start, finish)
        return items unless span.is_a?(Document::Span)

        Requires.new(request.source_paths).candidates(partial, request.path).each do |candidate|
          text = candidate.directory ? "#{candidate.label}/" : candidate.label
          kind = if candidate.directory
                   LSProtocol::CompletionItemKind::Folder
                 else
                   LSProtocol::CompletionItemKind::File
                 end
          items << LSProtocol::CompletionItem.new(
            label: candidate.label,
            kind: kind,
            text_edit: LSProtocol::TextEdit.new(range: span.to_range, new_text: text),
          )
        end
        items
      end

      private def word_start(source : String, offset : Int32) : Int32
        bytes = source.to_slice
        start = offset
        while start > 0 && identifier?(bytes[start - 1])
          start -= 1
        end
        start
      end

      private def identifier?(byte : UInt8) : Bool
        char = byte.chr
        byte >= 0x80 || char.alphanumeric? || char == '_' || char == '?' || char == '!'
      end

      private def calls(
        target : Syntax::OnCall,
        prefix : String,
      ) : Array(LSProtocol::CompletionItem)
        call = target.node
        items = Array(LSProtocol::CompletionItem).new
        receiver = @receiver.of_call(call, target.context)
        if receiver.is_a?(Resolve::Resolved)
          @methods.candidates(receiver).each do |entry|
            next unless entry.name.starts_with?(prefix)
            next unless reachable?(entry, call, target.context)

            items << method_item(entry, returned_on(entry, receiver))
          end
        end
        return items if call.obj

        items.concat(named_arguments(target, prefix))
        variables(target.context).each do |name|
          next unless name.starts_with?(prefix)

          items << LSProtocol::CompletionItem.new(
            label: name,
            kind: LSProtocol::CompletionItemKind::Variable,
            label_details: typed_details(@receiver.variable(name, target.context)),
          )
        end
        @workspace.defs_of(Index::TopLevel.new).each do |entry|
          next unless entry.name.starts_with?(prefix)
          next unless @methods.own?(entry, target.context.path)

          items << method_item(entry, returned_on(entry, Resolve::ProgramRef.new))
        end
        items
      end

      private def variables(context : Syntax::Context) : Set(String)
        names = Set(String).new
        context.def_node.try { |definition| names.concat(Syntax::DefinedVariables.of(definition)) }
        context.blocks.each do |call|
          call.block.try &.args.each { |argument| names << argument.name }
        end
        names.delete(PLACEHOLDER)
        names
      end

      private def paths(
        target : Syntax::OnPath,
        prefix : String,
      ) : Array(LSProtocol::CompletionItem)
        names = target.node.names[0...-1]
        items = Array(LSProtocol::CompletionItem).new
        parents = if names.empty?
                    scope_chain(target.context)
                  else
                    named = Syntax::Named.new(names, target.node.global?)
                    located = @types.locate_any(named, Resolve::Scope.of(target.context))
                    owners = Array(Index::Owner).new
                    owners << located if located.is_a?(Index::Identity)
                    owners
                  end
        parents.each do |parent|
          children_of(parent, target).each do |child|
            next unless child.name.starts_with?(prefix)

            items << child_item(child)
          end
        end
        items
      end

      private def out_of_reach?(identity : Index::Identity, target : Syntax::OnPath) : Bool
        wrapping = @workspace.wrapping_macro(identity)
        return false unless wrapping
        return true if target.node.names.size > 1

        target.context.declaring_blocks.none?(&.name.==(wrapping))
      end

      private def scope_chain(context : Syntax::Context) : Array(Index::Owner)
        chain = Array(Index::Owner).new
        current = context.owner
        while current.is_a?(Index::Identity)
          chain << current
          current = current.parent
        end
        chain << Index::TopLevel.new
        chain
      end

      private def children_of(parent : Index::Owner, target : Syntax::OnPath) : Array(Child)
        found = Array(Child).new
        prefix = case parent
                 in Index::Identity then "#{parent.name}::"
                 in Index::TopLevel then ""
                 end
        @workspace.each_file do |file|
          file.namespaces.each do |entry|
            next unless direct_child?(entry.name, prefix)
            next if out_of_reach?(entry.identity, target)

            found << TypeChild.new(entry.name.lchop(prefix), namespace_kind(entry))
          end
          file.constants.each do |entry|
            next unless direct_child?(entry.name, prefix)
            next if out_of_reach?(entry.identity, target)

            found << ConstantChild.new(entry.name.lchop(prefix), entry)
          end
          file.aliases.each do |entry|
            next unless direct_child?(entry.name, prefix)
            next if out_of_reach?(entry.identity, target)

            found << TypeChild.new(entry.name.lchop(prefix), LSProtocol::CompletionItemKind::Class)
          end
        end
        found
      end

      private def direct_child?(name : String, prefix : String) : Bool
        return false unless name.starts_with?(prefix)

        rest = name.lchop(prefix)
        !rest.empty? && !rest.includes?("::")
      end

      private def namespace_kind(entry : Index::Namespace) : LSProtocol::CompletionItemKind
        case entry
        in Index::ClassNamespace
          return LSProtocol::CompletionItemKind::Struct if entry.kind.struct?

          LSProtocol::CompletionItemKind::Class
        in Index::ModuleNamespace, Index::LibNamespace
          LSProtocol::CompletionItemKind::Module
        in Index::EnumNamespace
          LSProtocol::CompletionItemKind::Enum
        in Index::AnnotationNamespace
          LSProtocol::CompletionItemKind::Interface
        end
      end

      private def method_item(entry : Index::Def, returned : String?) : LSProtocol::CompletionItem
        required = entry.parameters.select do |parameter|
          parameter.kind.positional? && parameter.default.nil?
        end
        details = LSProtocol::CompletionItemLabelDetails.new(
          detail: parameter_list(entry),
          description: returned,
        )
        if required.empty?
          return LSProtocol::CompletionItem.new(
            label: entry.name,
            kind: LSProtocol::CompletionItemKind::Property,
            detail: qualified_signature(entry),
            label_details: details,
            insert_text: entry.name,
            insert_text_format: LSProtocol::InsertTextFormat::PlainText,
          )
        end

        placeholders = required.map_with_index do |parameter, index|
          "${#{index + 1}:#{parameter.external_name}}"
        end
        LSProtocol::CompletionItem.new(
          label: entry.name,
          kind: LSProtocol::CompletionItemKind::Method,
          detail: qualified_signature(entry),
          label_details: details,
          insert_text: "#{entry.name}(#{placeholders.join(", ")})",
          insert_text_format: LSProtocol::InsertTextFormat::Snippet,
        )
      end

      private def parameter_list(entry : Index::Def) : String?
        return if entry.parameters.empty?

        "(#{entry.parameters.join(", ")})"
      end

      private def qualified_signature(entry : Index::Def) : String
        String.build do |io|
          io << entry.qualified
          parameter_list(entry).try { |list| io << list }
          Index::Restrictions.write(io, entry.return_type)
        end
      end

      private def typed_details(
        resolution : Resolve::Resolution,
      ) : LSProtocol::CompletionItemLabelDetails
        description = resolution.is_a?(Resolve::Unknown) ? UNKNOWN : resolution.to_s
        LSProtocol::CompletionItemLabelDetails.new(description: description)
      end

      private def child_item(child : Child) : LSProtocol::CompletionItem
        case child
        in TypeChild
          LSProtocol::CompletionItem.new(label: child.name, kind: child.kind)
        in ConstantChild
          LSProtocol::CompletionItem.new(
            label: child.name,
            kind: LSProtocol::CompletionItemKind::Constant,
            label_details: typed_details(@receiver.type_of(child.entry)),
          )
        end
      end

      private def inferred_on(entry : Index::Def, receiver : Resolve::Resolved) : String?
        returned = @receiver.return_type(entry, receiver)
        return returned.to_s unless returned.is_a?(Resolve::Unknown)

        written = Index::Restrictions.text(@receiver.annotated(entry).return_type)
        return written if written

        UNKNOWN unless Resolve::Special.for(entry)
      end

      private def returned_on(entry : Index::Def, receiver : Resolve::Resolved) : String?
        written = Index::Restrictions.text(entry.return_type)
        return inferred_on(entry, receiver) unless written

        owner = entry.owner
        return written if owner.is_a?(Index::TopLevel)

        instance = receiver.is_a?(Resolve::MetaRef) ? receiver.of : receiver
        return written unless instance.is_a?(Resolve::TypeRef)

        bindings = @types.bindings(instance, owner)
        return written if bindings.is_a?(Resolve::Unknown)

        type_vars = @types.type_vars_of(owner) + entry.free_vars
        scope = Resolve::Scope.new(
          owner, type_vars, bindings + [Resolve::Binding.new("self", instance)], entry.path
        )
        resolved = @types.resolve(entry.return_type, scope)
        resolved.is_a?(Resolve::Resolved) ? resolved.to_s : written
      end

      private def reachable?(
        entry : Index::Def,
        call : Crystal::Call,
        context : Syntax::Context,
      ) : Bool
        return false unless @methods.own?(entry, context.path)

        obj = call.obj
        return true if obj.nil?
        return true if obj.is_a?(Crystal::Var) && Syntax::WellKnown::SelfName.named?(obj.name)

        return false if Syntax::WellKnown::Initialize.named?(entry.name)

        case entry.visibility
        in .public?    then true
        in .private?   then false
        in .protected? then !@methods.protected_from?(entry, context.owner)
        end
      end

      private def instance_vars(
        target : Syntax::OnInstanceVar,
        prefix : String,
        request : Request,
        start : Int32,
      ) : Array(LSProtocol::CompletionItem)
        items = Array(LSProtocol::CompletionItem).new
        owner = target.context.owner
        return items if owner.is_a?(Index::TopLevel) || target.name.starts_with?("@@")

        replaced = sigil_span(request.text, start - 1, request.offset)
        return items unless replaced

        wanted = "@#{prefix}"
        names = Set(String).new
        @methods.levels(owner).each do |level|
          @workspace.instance_vars_of(level).each do |entry|
            next unless entry.name.starts_with?(wanted) && names.add?(entry.name)

            items << LSProtocol::CompletionItem.new(
              label: entry.name,
              kind: LSProtocol::CompletionItemKind::Field,
              label_details: typed_details(@receiver.instance_var(entry.name, target.context)),
              text_edit: LSProtocol::TextEdit.new(range: replaced.to_range, new_text: entry.name),
            )
          end
        end
        items
      end

      private def sigil_span(text : Document::Text, from : Int32, to : Int32) : Document::Span?
        first = text.point_at(from)
        last = text.point_at(to)
        return if first.is_a?(Document::OutOfRange) || last.is_a?(Document::OutOfRange)

        span = text.span(first, last)
        span.is_a?(Document::Span) ? span : nil
      end

      private def named_arguments(
        target : Syntax::OnCall,
        prefix : String,
      ) : Array(LSProtocol::CompletionItem)
        items = Array(LSProtocol::CompletionItem).new
        slot = slot_of(target)
        return items unless slot

        receiver = @receiver.of_call(slot.call, target.context)
        return items unless receiver.is_a?(Resolve::Resolved)

        given = slot.call.named_args.try(&.map(&.name)) || Array(String).new
        seen = Set(String).new
        @methods.named_on(receiver, slot.call.name, target.context.path).each do |entry|
          entry.parameters.each_with_index do |parameter, index|
            next unless parameter.kind.unprefixed?
            next if parameter.kind.positional? && index < slot.position

            name = parameter.external_name
            next if given.includes?(name)
            next unless name.starts_with?(prefix) && seen.add?(name)

            items << LSProtocol::CompletionItem.new(
              label: "#{name}:",
              kind: LSProtocol::CompletionItemKind::Property,
              label_details: LSProtocol::CompletionItemLabelDetails.new(
                description: Index::Restrictions.text(parameter.restriction)
              ),
              insert_text: "#{name}: ",
              insert_text_format: LSProtocol::InsertTextFormat::PlainText,
            )
          end
        end
        items
      end

      private def slot_of(target : Syntax::OnCall) : Slot?
        child = target.node
        target.context.ancestors.reverse_each do |node|
          next if node.same?(child)
          next unless node.is_a?(Crystal::Call)

          position = node.args.index(&.same?(child))
          return Slot.new(node, position) if position
          return
        end
        nil
      end
    end
  end
end
