require "file_utils"

def with_project(
  source : String,
  & : LspClient, String ->
) : Nil
  root = File.join(File.realpath(Dir.tempdir), "heucristic-project-#{Process.pid}")
  path = File.join(root, "src", "main.cr")
  FileUtils.mkdir_p(File.dirname(path))
  File.write(File.join(root, "shard.yml"), <<-YAML)
    name: main
    version: 0.1.0
    targets:
      main:
        main: src/main.cr
    YAML
  File.write(path, source)
  client = LspClient.in_process
  client.initialize!(root, semantic: File.expand_path("listing_semantic", __DIR__), ameba: false)
  client.await_stage(Heucristic::Server::Notice::Macros, Heucristic::Server::Stage::Done)
  uri = "file://#{path}"
  client.open(uri, source)
  client.await_diagnostics(uri) { true }
  yield client, uri
  client.shutdown
ensure
  FileUtils.rm_rf(root) if root
end
