require "../fibers"
require "../disk"
require "../log"
require "../crystal_version"
require "../syntax"
require "./collector"
require "./indexed"
require "./sites"
require "./event"

module Heucristic
  module Index
    module Loader
      extend self

      REPORT_EVERY    = 32
      DEFAULT_WORKERS =  2

      record Arrival, position : Int32, indexed : Indexed?

      def load(
        roots : Array(String),
        shim_roots : Array(String),
        version : CrystalVersion::Detected,
        events : Channel(Event),
        workers : Int32 = DEFAULT_WORKERS,
      ) : Nil
        started = Time.instant
        generated, shim_paths = glob(shim_roots).partition { |path| generated?(path) }
        shim_set = shim_paths.to_set
        project = roots.first?
        indexable = glob(roots).reject do |path|
          shim_set.includes?(path) || shard_spec?(path, project)
        end
        own, rest = indexable.partition do |path|
          own?(path, project)
        end
        first = own + shim_paths + generated
        paths = first + rest
        events.send(Started.new(paths.size))

        results = Channel(Arrival).new(paths.size + 1)
        workers = workers.clamp(1, Math.max(paths.size, 1))
        Fibers.detach(:indexer) do
          Fibers.parallel(:indexer, workers) do |worker|
            index_slice(paths, worker, workers, results, project, version)
          end
        end

        files = Array(File).new(paths.size)
        shims_by_path = Hash(String, File).new(initial_capacity: shim_paths.size)
        sites = Array(Sites).new
        pending = first.size
        project_indexed(files, shim_paths, shims_by_path, sites, events) if pending.zero?
        paths.size.times do |done|
          arrival = results.receive
          indexed = arrival.indexed
          if indexed
            file = indexed.file
            if shim_set.includes?(file.path)
              shims_by_path[file.path] = file
            else
              files << file
            end
            indexed.sites.try { |found| sites << found }
          end
          if arrival.position < first.size
            pending -= 1
            project_indexed(files, shim_paths, shims_by_path, sites, events) if pending.zero?
          end
          events.send(Advanced.new(done + 1, paths.size)) if (done + 1) % REPORT_EVERY == 0
        end
        shims = shim_paths.compact_map { |path| shims_by_path[path]? }
        events.send(Finished.new(files, shims, sites, Time.instant - started))
      end

      def glob(roots : Array(String)) : Array(String)
        roots.flat_map { |root| Dir.glob(::File.join(root, "**", "*.cr")) }.uniq!
      end

      def generated?(path : String) : Bool
        path.includes?("/generated/")
      end

      def shard_spec?(path : String, project : String?) : Bool
        return false unless project

        vendored = ::File.join(project, "lib") + "/"
        return false unless path.starts_with?(vendored)

        path[vendored.size..].split('/', 3)[1]? == "spec"
      end

      def index_path(
        path : String,
        project : String?,
        version : CrystalVersion::Detected,
      ) : Indexed?
        source = Disk.read(path)
        if source.is_a?(Disk::Unreadable)
          Log.info("skipping #{path}: #{source.reason}")
          return
        end

        index_source(path, source, version, project)
      end

      def index_source(
        path : String,
        source : String,
        version : CrystalVersion::Detected,
        project : String? = nil,
      ) : Indexed?
        tree = Syntax.parse(source, path)
        return if tree.is_a?(Syntax::Broken)

        text = Document::Text.new(source)
        file = Collector.collect(path, text, tree, version)
        sites = project && path.starts_with?(project) ? Sites.of(path, text, tree, version) : nil
        Indexed.new(file, sites)
      end

      private def project_indexed(
        files : Array(File),
        shim_paths : Array(String),
        shims_by_path : Hash(String, File),
        sites : Array(Sites),
        events : Channel(Event),
      ) : Nil
        shims = shim_paths.compact_map { |path| shims_by_path[path]? }
        events.send(ProjectIndexed.new(files.dup, shims, sites.dup))
      end

      private def own?(path : String, project : String?) : Bool
        return false unless project

        path.starts_with?(project + "/") && !path.starts_with?(::File.join(project, "lib") + "/")
      end

      private def index_slice(
        paths : Array(String),
        worker : Int32,
        workers : Int32,
        results : Channel(Arrival),
        project : String?,
        version : CrystalVersion::Detected,
      ) : Nil
        index = worker
        while index < paths.size
          results.send(Arrival.new(index, index_path(paths[index], project, version)))
          index += workers
        end
      end
    end
  end
end
