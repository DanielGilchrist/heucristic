require "../index/entry"
require "../index/workspace"
require "../resolve/methods"
require "../syntax/target"

module Heucristic
  module Server
    class Implementations
      def initialize(@workspace : Index::Workspace, @methods : Resolve::Methods) : Nil
      end

      def of(target : Syntax::Target, entries : Array(Index::Entry)) : Array(Index::Entry)
        found = Array(Index::Entry).new
        case target
        in Syntax::OnCall
          entries.each { |entry| found << entry if entry.is_a?(Index::Def) && !entry.abstract_def }
        in Syntax::OnDef
          entries.each { |entry| overriding(entry, found) if entry.is_a?(Index::Def) }
        in Syntax::OnPath
          entries.select(Index::Namespace).map(&.identity).uniq!.each do |identity|
            @methods.types_below(identity).each { |type| found.concat(@workspace.namespaces(type)) }
          end
        in Syntax::OnVar, Syntax::OnInstanceVar, Syntax::OnLiteral, Syntax::OnAutocast,
           Syntax::OnRequire
          nil
        end
        found.uniq!
      end

      private def overriding(entry : Index::Def, found : Array(Index::Entry)) : Nil
        found << entry unless entry.abstract_def
        owner = entry.owner
        return unless owner.is_a?(Index::Identity)

        @methods.types_below(owner).each do |type|
          @workspace.each_named(entry.name, type) do |candidate|
            next if candidate.abstract_def || candidate.receiver != entry.receiver

            found << candidate if candidate.arity.accepts?(entry.arity.required)
          end
        end
      end
    end
  end
end
