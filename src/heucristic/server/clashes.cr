require "lsprotocol"
require "../document/text"
require "../index/entry"
require "../index/workspace"
require "../syntax"
require "../syntax/local_uses"
require "../syntax/unfolded"
require "../syntax/variable_places"
require "./extent"
require "./preview"
require "./references"
require "./rename"
require "./rename_family"
require "./rename_spot"
require "./uri"

module Heucristic
  module Server
    class Clashes
      def initialize(@workspace : Index::Workspace, @references : References) : Nil
      end

      def local(
        text : Document::Text,
        spots : Array(RenameSpot),
        new_name : String,
      ) : Rename::Refused?
        preview = Preview.of(text, spots, new_name)
        first = preview.places.first?
        return unless first

        tree = Syntax.parse(preview.text.source, "")
        return unparsed(new_name) if tree.is_a?(Syntax::Broken)

        location = Crystal::Location.new("", first[1].line, first[1].column)
        uses = Syntax::LocalUses.of(
          Syntax::Unfolded.of(tree, preview.text, new_name).tree, preview.text, new_name, location
        )
        return if uses.size == preview.places.size

        Rename::Refused.new("#{new_name} already means something else here")
      end

      def family(
        family : RenameFamily,
        spots : Array(RenameSpot),
        new_name : String,
        & : String -> Document::Text?
      ) : Rename::Refused?
        declared(family, new_name) || captured(spots, new_name) { |path| yield path }
      end

      private def declared(family : RenameFamily, new_name : String) : Rename::Refused?
        family.defs.each do |entry|
          next if entry.origin.enum_predicate?

          written = family.form_of(entry).written(new_name)
          written += "=" if entry.name.ends_with?('=') && !written.ends_with?('=')
          next if written == entry.name

          other = family.alike(entry, written).find { |found| !family.defs.includes?(found) }
          return already(other.qualified) if other
        end
        family.variables.each do |variable|
          written = RenameSpot::Form.of_variable(variable.name).written(new_name)
          next if written == variable.name

          unless @references.of_instance_var(written, variable.owner, Everywhere.new).empty?
            return already("#{written} in #{variable.owner.name}")
          end
        end
        family.types.map(&.identity).uniq!.each do |current|
          identity = renamed(current, family.type_form.written(new_name))
          next if identity == current
          return already(identity.name) if declared?(identity)

          other = @references.hidden_by(current, identity)
          next unless other

          if other == identity
            return Rename::Refused.new("#{identity.name} is a type variable where it is used")
          end

          return Rename::Refused.new("#{identity.name} would be confused with #{other.name}")
        end
        nil
      end

      private def captured(
        spots : Array(RenameSpot),
        new_name : String,
        & : String -> Document::Text?
      ) : Rename::Refused?
        spots.group_by(&.location.uri).each do |uri, group|
          next unless group.any?(&.form.method?)

          path = Uri.to_path(uri.to_s)
          text = yield path if path.is_a?(String)
          next unless text

          preview = Preview.of(text, group, new_name)
          tree = Syntax.parse(preview.text.source, "")
          return unparsed(new_name) if tree.is_a?(Syntax::Broken)

          variables = Syntax::VariablePlaces.in(
            Syntax::Unfolded.of(tree, preview.text, new_name).tree
          )
          caught = preview.places.find do |spot, point|
            spot.form.method? && variables.includes?(point)
          end
          next unless caught

          return Rename::Refused.new(
            "#{new_name} is a local variable at #{File.basename(path.to_s)}:#{caught[1].line}"
          )
        end
        nil
      end

      private def unparsed(new_name : String) : Rename::Refused
        Rename::Refused.new("#{new_name} does not parse here")
      end

      private def already(name : String) : Rename::Refused
        Rename::Refused.new("#{name} already exists")
      end

      private def renamed(identity : Index::Identity, name : String) : Index::Identity
        parent = identity.parent
        case parent
        in Index::Identity then parent.child(name)
        in Index::TopLevel
          case identity
          in Index::Public      then Index::Public.new(name)
          in Index::FilePrivate then Index::FilePrivate.new(name, identity.path)
          end
        end
      end

      private def declared?(identity : Index::Identity) : Bool
        !(@workspace.namespaces(identity).empty? && @workspace.aliases(identity).empty? &&
          @workspace.constants(identity).empty?)
      end
    end
  end
end
