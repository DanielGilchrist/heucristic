require "json"
require "lsprotocol"
require "../crystal_version"
require "../index/loader"
require "../index/workspace"
require "../resolve/receiver"
require "./resolver_caches"
require "./uri"
require "./watched_change"

module Heucristic
  module Server
    class WatchedFiles
      REGISTRATION = "heucristic/watched-files"
      GLOB         = "**/*.cr"

      def self.supported?(capabilities : LSProtocol::ClientCapabilities) : Bool
        capabilities.workspace.try(&.did_change_watched_files).try(&.dynamic_registration) || false
      end

      def self.registration : LSProtocol::RegistrationParams
        watcher = LSProtocol::FileSystemWatcher.new(glob_pattern: GLOB)
        options = LSProtocol::DidChangeWatchedFilesRegistrationOptions.new(watchers: [watcher])
        registration = LSProtocol::Registration.new(
          id: REGISTRATION,
          method: LSProtocol::WORKSPACE_DID_CHANGE_WATCHED_FILES,
          register_options: JSON.parse(options.to_json),
        )
        LSProtocol::RegistrationParams.new(registrations: [registration])
      end

      def initialize(
        @workspace : Index::Workspace,
        @receiver : Resolve::Receiver,
        @caches : ResolverCaches,
      ) : Nil
      end

      def apply(
        changes : Array(LSProtocol::FileEvent),
        open : Set(String),
        skipped_roots : Array(String),
        root : String,
        version : CrystalVersion::Detected,
      ) : WatchedChange
        declared = false
        touched = false
        deleted = Array(String).new
        changes.each do |event|
          path = Uri.to_path(event.uri.to_s)
          next unless path.is_a?(String) && path.ends_with?(".cr")
          next if open.includes?(path) || Index::Loader.generated?(path)
          next if Index::Loader.shard_spec?(path, root)
          next if skipped_roots.any? { |skipped| path.starts_with?(skipped + "/") }

          case event.type
          in .created?, .changed?
            indexed = Index::Loader.index_path(path, root, version)
            next unless indexed

            declared = @workspace.update(indexed.file) || declared
            sites = indexed.sites
            sites ? @workspace.update_sites(sites) : @workspace.remove_sites(path)
          in .deleted?
            @workspace.remove(path)
            @workspace.remove_sites(path)
            deleted << path
            declared = true
          end
          @receiver.forget(path)
          touched = true
        end
        @caches.invalidate if declared
        WatchedChange.new(touched, deleted)
      end
    end
  end
end
