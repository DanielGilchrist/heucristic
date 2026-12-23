require "lsprotocol"
require "../index/evident"
require "../index/sites"
require "../index/workspace"
require "../resolve/receiver"
require "../syntax/local_targets"

module Heucristic
  module Server
    class InlayHints
      REFRESH = "heucristic/inlay-hints"
      IGNORED = '_'

      def initialize(@workspace : Index::Workspace, @receiver : Resolve::Receiver) : Nil
      end

      def in_lines(sites : Index::Sites, lines : Range(Int32, Int32)) : Array(LSProtocol::InlayHint)
        @receiver.focus(sites.path)
        hints = Array(LSProtocol::InlayHint).new
        version = @workspace.crystal_version
        Syntax::LocalTargets.in(sites.tree, lines, sites.path, version).each do |target|
          next if stated?(target) || target.node.name.starts_with?(IGNORED)

          type = @receiver.variable(target.node.name, target.context)
          next if type.is_a?(Resolve::Unknown)

          hint(target.node, type, sites.text).try { |found| hints << found }
        end
        hints
      end

      private def stated?(target : Syntax::LocalTarget) : Bool
        case target
        in Syntax::BlockLocal then false
        in Syntax::AssignedLocal
          value = target.value
          !value.nil? && Index::Evident.type(value).is_a?(Syntax::Type)
        end
      end

      private def hint(
        node : Crystal::Var,
        type : Resolve::Resolved,
        text : Document::Text,
      ) : LSProtocol::InlayHint?
        location = node.location
        span = location ? text.span_at(location, node.name.size) : nil
        return unless span

        LSProtocol::InlayHint.new(
          label: ": #{type}",
          position: span.to_range.end,
          kind: LSProtocol::InlayHintKind::Type,
          padding_left: true,
        )
      end
    end
  end
end
