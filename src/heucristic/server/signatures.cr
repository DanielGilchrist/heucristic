require "lsprotocol"
require "../document/text"
require "../index/macro_call"
require "../index/signature"
require "../index/workspace"
require "../resolve/methods"
require "../resolve/receiver"
require "../syntax"
require "../syntax/open_call"
require "../syntax/well_known"

module Heucristic
  module Server
    class Signatures
      TRIGGERS    = ["(", ","]
      PLACEHOLDER = "zzheucristic"
      NAMED       = ": nil"

      record Signature, parameters : Array(Index::Parameter), returned : String?, fits : Bool

      def initialize(
        @workspace : Index::Workspace,
        @methods : Resolve::Methods,
        @receiver : Resolve::Receiver,
      ) : Nil
      end

      def help(text : Document::Text, offset : Int32, path : String) : LSProtocol::SignatureHelp?
        @receiver.focus(path)
        open = open_call(text, offset, path)
        case open
        in Syntax::NoOpenCall then nil
        in Syntax::OpenCall   then render(open, signatures(open))
        end
      ensure
        @receiver.forget(path)
      end

      private def open_call(
        text : Document::Text,
        offset : Int32,
        path : String,
      ) : Syntax::OpenCall | Syntax::NoOpenCall
        cursor = skip_spaces(text.source, offset)
        filler = expects_argument?(text, cursor) ? PLACEHOLDER : ""
        {filler, filler + NAMED}.each do |inserted|
          probe = text.splice(cursor, cursor, inserted)
          point = probe.point_at(cursor)
          next if point.is_a?(Document::OutOfRange)

          parsed = Syntax.recover(probe.source, path)
          case parsed
          in Syntax::Broken    then next
          in Syntax::Recovered then found = find(parsed.tree, point, path)
          in Crystal::ASTNode  then return find(parsed, point, path)
          end
          return found if found.is_a?(Syntax::OpenCall)
        end
        Syntax::NoOpenCall.new
      end

      private def find(
        tree : Crystal::ASTNode,
        point : Document::Point,
        path : String,
      ) : Syntax::OpenCall | Syntax::NoOpenCall
        Syntax::OpenCall.find(tree, point, path, @workspace.crystal_version)
      end

      private def skip_spaces(source : String, offset : Int32) : Int32
        bytes = source.to_slice
        while offset < bytes.size && bytes[offset] === ' '
          offset += 1
        end
        offset
      end

      private def expects_argument?(text : Document::Text, offset : Int32) : Bool
        following = text.source.to_slice[offset]?.try(&.chr)
        return false unless following.nil? || following.in?('\n', '\r', ')', ']', '}', ',', '#')

        point = text.point_at(offset)
        return false if point.is_a?(Document::OutOfRange)

        row = point.line - 1
        written = code((text.line?(row) || "")[0, point.column - 1]).rstrip
        while written.empty? && row > 0
          row -= 1
          written = code(text.line?(row) || "").rstrip
        end
        written[-1]?.try(&.in?('(', ',', ':')) || false
      end

      private def code(line : String) : String
        quote = nil
        escaped = false
        line.each_char_with_index do |char, index|
          if escaped
            escaped = false
          elsif char == '\\'
            escaped = true
          elsif quote
            quote = nil if char == quote
          elsif char.in?('"', '\'')
            quote = char
          elsif char == '#'
            return line[0, index]
          end
        end
        line
      end

      private def signatures(open : Syntax::OpenCall) : Array(Signature)
        call = open.node
        context = open.context
        macros = Index::MacroCall.like?(call, @workspace) ? @workspace.macros(call.name) : nil
        if macros && !macros.empty? && !@receiver.macro_precedence(call, context).def?
          return macros.map do |entry|
            Signature.new(entry.parameters, nil, takes?(entry.parameters, call))
          end
        end

        receiver = @receiver.of_call(call, context)
        return Array(Signature).new if receiver.is_a?(Resolve::Unknown)

        shape = @receiver.shape_of(call, context)
        named(call, receiver, context).map do |entry|
          parameters = @receiver.parameters(entry, receiver, shape.types)
          returned = @receiver.return_type(entry, receiver, shape.types)
          admitted = @methods.rejected_argument(entry, shape, :check, receiver).nil?
          Signature.new(
            parameters,
            returned.is_a?(Resolve::Unknown) ? nil : returned.to_s,
            admitted && takes?(entry.parameters, call),
          )
        end
      end

      private def named(
        call : Crystal::Call,
        receiver : Resolve::Resolved,
        context : Syntax::Context,
      ) : Array(Index::Def)
        if call.obj.nil? && Syntax::WellKnown::Super.named?(call.name)
          return @receiver.super_targets(call, context)
        end

        found = @methods.candidates(receiver).select do |entry|
          entry.name == call.name && @methods.callable_from?(entry, call, context)
        end
        if found.empty? && call.obj.nil?
          @workspace.each_named(call.name, Index::TopLevel.new) do |entry|
            found << entry if @methods.own?(entry, context.path)
          end
        end
        found.uniq! { |entry| entry.parameters.map(&.identity) }
      end

      private def takes?(parameters : Array(Index::Parameter), call : Crystal::Call) : Bool
        positional = parameters.count(&.kind.positional?)
        return false if call.args.size > positional && parameters.none?(&.kind.splat?)

        given = call.named_args
        return true if given.nil? || parameters.any?(&.kind.double_splat?)

        given.all? do |argument|
          argument.name == PLACEHOLDER || parameters.any?(&.external_name.==(argument.name))
        end
      end

      private def render(
        open : Syntax::OpenCall,
        signatures : Array(Signature),
      ) : LSProtocol::SignatureHelp?
        return if signatures.empty?

        rendered = signatures.map { |signature| information(open, signature) }
        chosen = signatures.index(&.fits) || 0
        LSProtocol::SignatureHelp.new(
          signatures: rendered,
          active_signature: chosen.to_u32,
          active_parameter: rendered[chosen].active_parameter,
        )
      end

      private def information(
        open : Syntax::OpenCall,
        signature : Signature,
      ) : LSProtocol::SignatureInformation
        written = Array(LSProtocol::ParameterInformation).new(signature.parameters.size)
        label = "#{open.node.name}("
        Index::Signature.each_listed(signature.parameters) do |before, parameter|
          label += before
          start = units(label)
          label += parameter.to_s
          written << LSProtocol::ParameterInformation.new(label: [start, units(label)])
        end
        label += ")"
        signature.returned.try { |type| label += " : #{type}" }
        LSProtocol::SignatureInformation.new(
          label: label,
          active_parameter: active(open, signature.parameters).try(&.to_u32),
          parameters: written,
        )
      end

      private def active(
        open : Syntax::OpenCall,
        parameters : Array(Index::Parameter),
      ) : Int32?
        slot = open.slot
        case slot
        in Syntax::PositionalSlot
          return slot.index if parameters[slot.index]?.try(&.kind.positional?)
          splat = parameters.index(&.kind.splat?)
          return splat if splat || slot.index > parameters.count(&.kind.positional?)

          next_unnamed(open.node, parameters)
        in Syntax::NamedSlot
          named = parameters.index { |parameter| takes_name?(parameter, slot.name) }
          return named if named || slot.name != PLACEHOLDER

          next_unnamed(open.node, parameters)
        end
      end

      private def next_unnamed(call : Crystal::Call, parameters : Array(Index::Parameter)) : Int32?
        given = call.named_args.try(&.map(&.name)) || Array(String).new
        parameters.each_with_index do |parameter, index|
          next if parameter.kind.positional? && index < call.args.size
          next if given.includes?(parameter.external_name)

          return index if parameter.kind.unprefixed? || parameter.kind.double_splat?
        end
        nil
      end

      private def takes_name?(parameter : Index::Parameter, name : String) : Bool
        parameter.kind.unprefixed? && parameter.external_name == name
      end

      private def units(text : String) : UInt32
        text.each_char.sum(0_u32) { |char| char.ord > 0xFFFF ? 2_u32 : 1_u32 }
      end
    end
  end
end
