require "../index/workspace"
require "../syntax/instance_var_uses"
require "../syntax/unfolded"
require "./extent"

module Heucristic
  module Server
    class VariableMentions
      KEPT_NAMES = 8

      record Mention, sites : Index::Sites, owned : Syntax::InstanceVarUses::Owned

      def initialize(@workspace : Index::Workspace) : Nil
        @revision = 0_u64
        @everywhere = Hash(String, Array(Mention)).new
      end

      def of(name : String, extent : Extent) : Array(Mention)
        case extent
        in InFile     then search(name, extent)
        in Everywhere then remembered(name, extent)
        end
      end

      private def remembered(name : String, extent : Everywhere) : Array(Mention)
        unless @revision == @workspace.sites_revision
          @everywhere.clear
          @revision = @workspace.sites_revision
        end
        @everywhere.shift? if @everywhere.size >= KEPT_NAMES && !@everywhere.has_key?(name)
        @everywhere[name] ||= search(name, extent)
      end

      private def search(name : String, extent : Extent) : Array(Mention)
        found = Array(Mention).new
        @workspace.each_sites do |sites|
          next unless extent.covers?(sites.path) && sites.text.source.includes?(name)

          tree = Syntax::Unfolded.of(sites.tree, sites.text, name).tree
          Syntax::InstanceVarUses.of(
            tree, sites.path, sites.text, name, @workspace.crystal_version
          ).each { |owned| found << Mention.new(sites, owned) }
        end
        found
      end
    end
  end
end
