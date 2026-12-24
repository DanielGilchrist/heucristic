require "./file"
require "./macro_site"
require "./shims"
require "./workspace"
require "./accessor"
require "./synthesized"
require "./loaded_files"
require "../syntax/type"
require "../syntax/well_known"

module Heucristic
  module Index
    module Generated
      extend self

      EQUALITY_MACROS = {"def_equals", "def_equals_and_hash", "record"}
      BOOLEAN         = Syntax::Named.new(["Bool"], true)

      def merge(
        file : File,
        sites : Array(MacroSite),
        workspace : Workspace,
        shims : Shims,
        loaded : LoadedFiles,
      ) : File
        macros = Hash(Int32, String).new
        sites.each { |site| macros[site.line] = site.macro_name }
        modules = file.namespaces.select(ModuleNamespace).map(&.identity).to_set
        kept = Array(Def).new(file.defs.size)
        file.defs.each do |entry|
          line = entry.name_span.start_line.to_i + 1
          next if (constructor?(entry.name) && !modules.includes?(entry.owner)) ||
                  known?(entry, workspace, shims, loaded) ||
                  synthesized?(entry, macros, workspace, loaded)

          kept << (equality?(entry, macros[line]?) ? entry.copy_with(return_type: BOOLEAN) : entry)
        end
        macros_kept = file.macros.reject do |entry|
          workspace.macros(entry.name).any? do |existing|
            existing.path != entry.path && existing.owner == entry.owner
          end
        end
        variables = file.instance_vars.reject do |item|
          settled?(item.name, item.owner, item.path, workspace, loaded)
        end
        File.new(
          file.path, kept, file.namespaces, file.mixins, variables, file.aliases, file.constants,
          macros_kept, file.opaque
        )
      end

      private def settled?(
        name : String,
        owner : Identity,
        path : String,
        workspace : Workspace,
        loaded : LoadedFiles,
      ) : Bool
        workspace.instance_vars_of(owner).any? do |existing|
          existing.name == name && existing.path != path && loaded.includes?(existing.path) &&
            (existing.origin.declared? || existing.initialized)
        end
      end

      private def equality?(entry : Def, macro_name : String?) : Bool
        return false unless macro_name && EQUALITY_MACROS.includes?(macro_name)

        entry.name == "==" && entry.return_type.is_a?(Unrestricted)
      end

      private def synthesized?(
        entry : Def,
        macros : Hash(Int32, String),
        workspace : Workspace,
        loaded : LoadedFiles,
      ) : Bool
        macro_name = macros[entry.name_span.start_line.to_i + 1]?
        return false unless macro_name && synthesized_macro?(macro_name)

        workspace.named(entry.name).any? do |existing|
          existing.path != entry.path && loaded.includes?(existing.path) &&
            existing.owner == entry.owner && existing.receiver == entry.receiver
        end
      end

      private def constructor?(name : String) : Bool
        known = Syntax::WellKnown.from_name(name)
        !known.nil? && (known.new? || known.allocate?)
      end

      private def synthesized_macro?(name : String) : Bool
        return true if Accessor.from_name(name)

        synthesized = Synthesized.from_name(name)
        !synthesized.nil? && (synthesized.record? || synthesized.delegate?)
      end

      private def known?(
        entry : Def,
        workspace : Workspace,
        shims : Shims,
        loaded : LoadedFiles,
      ) : Bool
        return true if shims.find(entry)

        workspace.named(entry.name).any? do |existing|
          existing.path != entry.path && loaded.includes?(existing.path) &&
            existing.same_identity?(entry) && entry.visible_from?(existing.path)
        end
      end
    end
  end
end
