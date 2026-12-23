require "../index/entry"
require "../index/workspace"
require "../resolve/autocasts"
require "../resolve/methods"
require "../resolve/receiver"
require "../resolve/types"
require "../syntax/target"
require "../syntax/type_reader"

module Heucristic
  module Server
    class TypeDefinitions
      def initialize(
        @workspace : Index::Workspace,
        @types : Resolve::Types,
        @methods : Resolve::Methods,
        @receiver : Resolve::Receiver,
      ) : Nil
        @autocasts = Resolve::Autocasts.new(@types, @methods, @receiver)
      end

      def of(target : Syntax::Target, entries : Array(Index::Entry)) : Array(Index::Entry)
        found = Array(Index::Entry).new
        identities(types(target, entries)).each do |identity|
          found.concat(@workspace.namespaces(identity))
        end
        found
      end

      private def types(
        target : Syntax::Target,
        entries : Array(Index::Entry),
      ) : Array(Resolve::Resolution)
        case target
        in Syntax::OnCall
          one(@receiver.type_of(target.node, Resolve::Frame.of(target.context)))
        in Syntax::OnVar         then one(@receiver.variable(target.name, target.context))
        in Syntax::OnInstanceVar then one(@receiver.instance_var(target.name, target.context))
        in Syntax::OnLiteral     then one(@receiver.typed(target.node, target.context))
        in Syntax::OnAutocast    then one(@autocasts.of(target))
        in Syntax::OnDef
          written = target.node.return_type
          return Array(Resolve::Resolution).new unless written

          one(@receiver.resolved(Syntax::TypeReader.read(written), target.context))
        in Syntax::OnPath    then entries.compact_map { |entry| type_of(entry) }
        in Syntax::OnRequire then Array(Resolve::Resolution).new
        end
      end

      private def one(resolution : Resolve::Resolution) : Array(Resolve::Resolution)
        [resolution] of Resolve::Resolution
      end

      private def type_of(entry : Index::Entry) : Resolve::Resolution?
        case entry
        in Index::Constant
          @receiver.type_of(entry)
        in Index::Namespace
          Resolve::TypeRef.new(entry.identity, Array(Resolve::Resolution).new)
        in Index::Alias
          aliased(entry)
        in Index::Def, Index::InstanceVar
          nil
        end
      end

      private def aliased(entry : Index::Alias) : Resolve::Resolution
        scope = Resolve::Scope.new(
          Index::TopLevel.new, Array(String).new, Array(Resolve::Binding).new, entry.path
        )
        @types.resolve(Syntax::Named.new(entry.identity.name.split("::"), true), scope)
      end

      private def identities(resolutions : Array(Resolve::Resolution)) : Array(Index::Identity)
        members = resolutions.flat_map { |resolution| Resolve::UnionRef.members_of(resolution) }
        found = members.compact_map { |member| identity_of(member) }.uniq!
        others = found.reject(CoreType::Nil.identity)
        others.empty? ? found : others
      end

      private def identity_of(member : Resolve::Resolution) : Index::Identity?
        case member
        in Resolve::TypeRef
          member.identity
        in Resolve::MetaRef
          identity_of(member.of)
        in Resolve::UnionRef, Resolve::TypeVar, Resolve::ProgramRef, Resolve::Unknown
          nil
        end
      end
    end
  end
end
