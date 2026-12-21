require "../crystal_env"
require "../disk"
require "../fibers"
require "../index/loader"
require "../index/shims"
require "../index/workspace"
require "../resolve/methods"
require "../resolve/receiver"
require "../resolve/types"
require "../server/shim_roots"
require "../syntax"
require "../syntax/uses"
require "./report"
require "./unavailable"

module Heucristic
  module Untyped
    class Survey
      def self.of(root : String) : Report | Unavailable
        stdlib = CrystalEnv.source_paths(root)
        return Unavailable.new(stdlib.reason) if stdlib.is_a?(CrystalEnv::Unavailable)

        version = CrystalEnv.version
        return Unavailable.new(version.reason) if version.is_a?(CrystalVersion::Unknown)

        finished = indexed(root, stdlib, version)
        workspace = Index::Workspace.new
        workspace.crystal_version = version
        workspace.replace_all(finished.files)
        shims = Index::Shims.new
        shims.replace_all(finished.shims)
        survey = new(root, stdlib, workspace, shims)
        Dir.glob(File.join(root, "src", "**", "*.cr")).sort!.each do |path|
          survey.add(path, Disk.read(path))
        end
        survey.report
      end

      def initialize(
        @root : String,
        @libraries : Array(String),
        @workspace : Index::Workspace,
        shims : Index::Shims,
      ) : Nil
        types = Resolve::Types.new(@workspace)
        methods = Resolve::Methods.new(@workspace, types)
        @receiver = Resolve::Receiver.new(@workspace, shims, types, methods)
        @sites = Hash(Gap::Fixable, Array(Site)).new
        @unreadable = Array(Disk::Unreadable).new
        @calls = 0
      end

      def add(path : String, source : String | Disk::Unreadable) : Nil
        return @unreadable << source if source.is_a?(Disk::Unreadable)

        tree = Syntax.parse(source, path)
        return unless tree.is_a?(Crystal::ASTNode)

        @receiver.focus(path)

        Syntax::Uses.in(tree, path, @workspace.crystal_version).calls.each do |site|
          note(path, site)
        end
      end

      def report : Report
        gaps = @sites.map { |fix, sites| Gap.new(fix, sites) }
        Report.new(@root, @libraries, @calls, gaps, @unreadable)
      end

      private def self.indexed(
        root : String,
        stdlib : Array(String),
        version : CrystalVersion::Known,
      ) : Index::Finished
        events = Channel(Index::Event).new(64)
        shim_roots = Server::ShimRoots.for(root)
        Fibers.detach(:indexer) { Index::Loader.load([root] + stdlib, shim_roots, version, events) }
        loop do
          event = events.receive
          return event if event.is_a?(Index::Finished)
        end
      end

      private def note(path : String, site : Syntax::Uses::CallSite) : Nil
        location = site.call.name_location
        return unless location

        @calls += 1
        result = @receiver.result_of(site.call, Resolve::Frame.of(site.context))
        return unless result.is_a?(Resolve::Unknown)

        fix = result.fix
        return if fix.is_a?(Resolve::Unknown::NoFix)

        sites = @sites[fix] ||= Array(Site).new
        sites << Site.new(path, location.line_number, location.column_number)
      end
    end
  end
end
