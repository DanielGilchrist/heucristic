require "../index/path_use"
require "../index/workspace"
require "../resolve/resolution"
require "../syntax/macro_paths"
require "../syntax/unfolded"
require "./extent"

module Heucristic
  module Server
    class Search
      record InSites, path : String, name : String

      getter reached : Hash(UInt64, Array(Index::Def) | Resolve::Unknown)

      def initialize(@workspace : Index::Workspace) : Nil
        @reached = Hash(UInt64, Array(Index::Def) | Resolve::Unknown).new
        @mentioning = Hash(String, Array(Index::Sites)).new
        @with_macros = Hash(String, Array(Index::Sites)).new
        @unfolded = Hash(InSites, Syntax::Unfolded).new
        @macro_paths = Hash(InSites, Array(Index::PathUse)).new
      end

      def mentioning(name : String, extent : Extent) : Array(Index::Sites)
        case extent
        in InFile
          sites = @workspace.sites(extent.path)
          sites && mentions?(sites, name) ? [sites] : Array(Index::Sites).new
        in Everywhere
          @mentioning[name] ||= everywhere { |sites| mentions?(sites, name) }
        end
      end

      def with_macros(name : String, extent : Extent) : Array(Index::Sites)
        case extent
        in InFile then mentioning(name, extent).select { |sites| macros?(sites) }
        in Everywhere
          @with_macros[name] ||= mentioning(name, extent).select { |sites| macros?(sites) }
        end
      end

      def unfolded(sites : Index::Sites, name : String) : Syntax::Unfolded
        @unfolded[InSites.new(sites.path, name)] ||=
          Syntax::Unfolded.of(sites.tree, sites.text, name)
      end

      def macro_paths(sites : Index::Sites, name : String) : Array(Index::PathUse)
        @macro_paths[InSites.new(sites.path, name)] ||= paths_in(sites, name)
      end

      private def paths_in(sites : Index::Sites, name : String) : Array(Index::PathUse)
        found = Array(Index::PathUse).new
        Syntax::MacroPaths.of(
          sites.tree, unfolded(sites, name), sites.path, @workspace.crystal_version
        ).each do |site|
          Index::PathUse.each_of(sites, site) { |use| found << use if use.name == name }
        end
        found
      end

      private def everywhere(& : Index::Sites -> Bool) : Array(Index::Sites)
        found = Array(Index::Sites).new
        @workspace.each_sites { |sites| found << sites if yield sites }
        found
      end

      private def mentions?(sites : Index::Sites, name : String) : Bool
        sites.text.source.includes?(name)
      end

      private def macros?(sites : Index::Sites) : Bool
        source = sites.text.source
        source.includes?("{%") || source.includes?("{{") || source.includes?("macro ")
      end
    end
  end
end
