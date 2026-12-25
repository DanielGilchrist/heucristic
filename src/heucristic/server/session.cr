require "lsprotocol"
require "../version"
require "../log"
require "../project_root"
require "../index/synthesized"
require "../protocol/message"
require "../protocol/encoder"
require "../protocol/transport"
require "./open_documents"
require "../syntax"
require "../syntax/cursor"
require "../index/workspace"
require "../index/entry"
require "../index/shims"
require "./shim_roots"
require "../resolve/types"
require "../resolve/receiver"
require "../resolve/methods"
require "../index/loader"
require "./uri"
require "./watch_queue"
require "./watched_files"
require "./diagnostics"
require "./decoded_params"
require "./outcome"
require "./answer"
require "./located"
require "./place"
require "./progress"
require "./options"
require "./resolver_caches"
require "./macro_state"
require "./answerer"
require "./source_paths"
require "./crystal_detection"
require "./references"
require "./highlights"
require "./implementations"
require "./type_definitions"
require "./parameter_hint"
require "./symbols"
require "./completion"
require "./signatures"
require "./rename"
require "./renaming"
require "./unsure"
require "../index/sites"
require "./compiler_state"
require "./linter"
require "./unreachable_checker"
require "./formatter"
require "./format_result"
require "./fixer"
require "./fix_result"
require "./fixes"
require "./inlay_hints"
require "./inlay_setting"
require "./notice"
require "./indexed_payload"
require "./published"
require "./immediacy"
require "../check/suite"
require "../check/settled"
require "../untyped/inline"
require "../untyped/roots"
require "../index/collector"
require "../index/macro_target"

module Heucristic
  module Server
    class Session
      CHECK_DELAY = 300.milliseconds

      @root : String

      @workspace : Index::Workspace

      @semantic : String?

      @executable : String?

      @untyped : UntypedWarnings

      getter progress : Progress

      def initialize(@transport : Protocol::Transport, events : Channel(Index::Event)) : Nil
        @root = Dir.current
        @semantic = nil
        @executable = nil
        @published = Published.new
        @check_generations = Hash(String, Int32).new
        @sweep = 0
        @workspace = Index::Workspace.new
        @documents = OpenDocuments.new(@workspace)
        @compiler = CompilerState.new(events, @transport, @documents)
        @linter = Linter.new(events)
        @unreachable = UnreachableChecker.new(events)
        @unreachable_generation = 0
        @lint_generations = Hash(String, Int32).new
        @shims = Index::Shims.new
        @types = Resolve::Types.new(@workspace)
        @methods = Resolve::Methods.new(@workspace, @types)
        @receiver = Resolve::Receiver.new(@workspace, @shims, @types, @methods)
        @caches = ResolverCaches.new(@types, @methods, @receiver)
        @macros = MacroState.new(events, @transport, @workspace, @shims, @methods, @caches)
        @references = References.new(@workspace, @types, @methods, @receiver)
        @hints = ParameterHint.new(@workspace, @types, @receiver, @references)
        @sources = SourcePaths.new
        @answerer = Answerer.new(@workspace, @types, @methods, @receiver, @hints, @macros, @sources)
        @renaming = Renaming.new(
          @workspace, @types, @methods, @references, @answerer, @sources,
          MemberSymbols.new(@workspace, Resolve::Autocasts.new(@types, @methods, @receiver))
        )
        @highlights = Highlights.new(@references, @answerer)
        @implementations = Implementations.new(@workspace, @methods)
        @type_definitions = TypeDefinitions.new(@workspace, @types, @methods, @receiver)
        @symbols = Symbols.new(@workspace)
        reachable = Reachable.new(@workspace, @methods, @receiver)
        @completion = Completion.new(
          @workspace, @types, @methods, @receiver, @caches, reachable
        )
        @inlay_hints = InlayHints.new(@workspace, @receiver)
        @inlay = InlaySetting::Off
        @fixes = Fixes.new(@types, @receiver, reachable)
        @signatures = Signatures.new(@workspace, @methods, @receiver)
        @watched = WatchedFiles.new(@workspace, @receiver, @caches)
        @watch_queue = WatchQueue.new
        @watching = false
        @index_stdlib = true
        @untyped = UntypedWarnings::Off
        @progress = Progress.new(@transport, false)
      end

      def handle(request : Protocol::Request) : Outcome
        method = Protocol::Method.from_wire(request.method)
        unless method
          return error(
            request.id, Protocol::Encoder::METHOD_NOT_FOUND, "unsupported method #{request.method}"
          )
        end

        case method
        in .initialize?          then initialize_session(request)
        in .shutdown?            then reply(request.id, nil)
        in .hover?               then hover(request)
        in .definition?          then definition(request)
        in .implementation?      then implementation(request)
        in .type_definition?     then type_definition(request)
        in .references?          then references(request)
        in .document_symbol?     then document_symbols(request)
        in .completion?          then completion(request)
        in .signature_help?      then signature_help(request)
        in .rename?              then rename(request)
        in .prepare_rename?      then prepare_rename(request)
        in .document_highlight?  then highlight(request)
        in .inlay_hint?          then inlay_hints(request)
        in .workspace_symbol?    then workspace_symbols(request)
        in .document_formatting? then formatting(request)
        in .code_action?         then code_action(request)
        in .initialized?, .exit?, .did_open?, .did_change?, .did_close?, .did_save?,
           .did_change_watched_files?, .publish_diagnostics?, .progress?, .show_message?,
           .work_done_progress_create?, .register_capability?, .inlay_hint_refresh?
          error(
            request.id,
            Protocol::Encoder::INVALID_REQUEST,
            "#{request.method} is not a request",
          )
        end
      end

      def handle(notification : Protocol::Notification) : Outcome
        method = Protocol::Method.from_wire(notification.method)
        return Silence.new unless method

        case method
        in .exit?                     then Stop.new
        in .did_open?                 then did_open(notification)
        in .did_change?               then did_change(notification)
        in .did_close?                then did_close(notification)
        in .did_save?                 then did_save(notification)
        in .did_change_watched_files? then did_change_watched_files(notification)
        in .initialized?              then register_watchers
        in .initialize?, .shutdown?, .hover?, .definition?, .implementation?,
           .type_definition?, .references?, .document_symbol?,
           .completion?, .signature_help?, .rename?, .prepare_rename?,
           .document_highlight?, .workspace_symbol?, .document_formatting?,
           .code_action?, .publish_diagnostics?, .progress?, .show_message?,
           .work_done_progress_create?,
           .register_capability?, .inlay_hint?, .inlay_hint_refresh?
          Log.info("#{notification.method} arrived as a notification and was ignored")
          Silence.new
        end
      end

      def handle(response : Protocol::Response) : Outcome
        Silence.new
      end

      def detect_crystal : CrystalVersion::Detected
        @workspace.crystal_version = CrystalDetection.detect
      end

      getter index_workers : Int32 = Index::Loader::DEFAULT_WORKERS

      def index_roots : Array(String)
        roots = [@root]
        return roots unless @index_stdlib

        roots.concat(@sources.paths(@root))
      end

      def shim_roots : Array(String)
        ShimRoots.for(@root)
      end

      def project_indexed(event : Index::ProjectIndexed) : Nil
        install(event.files, event.shims, event.sites)
        @caches.invalidate
        @documents.each { |document| index_document(document) }
      end

      def indexed(event : Index::Finished) : Nil
        install(event.files, event.shims, event.sites)
        @macros.restore
        @caches.invalidate
        @documents.each { |document| index_document(document) }
        apply_watched(@watch_queue.release)
        @transport.send(Protocol::Encoder.notification(
          Notice::Indexed.method,
          IndexedPayload.new(
            @workspace.size, @shims.size, event.elapsed.total_milliseconds.round
          ),
        ))
        refresh_hints
        @macros.indexed(@root, @semantic)
        @compiler.start(@root, @executable)
      end

      def macros_started(event : Index::MacrosStarted) : Nil
        @macros.started(event)
      end

      def macros_expanded(event : Index::MacrosExpanded) : Nil
        @macros.expanded(event, @root, @semantic, @documents.paths)
        sweep
        @macros.finished(@root, @semantic, event.target)
      end

      def macros_failed(event : Index::MacrosFailed) : Nil
        @macros.failed(event)
        sweep
        @macros.finished(@root, @semantic, event.target)
      end

      def macros_unavailable(event : Index::MacrosUnavailable) : Nil
        @macros.unavailable(event)
        sweep
        @macros.finished(@root, @semantic, event.target)
      end

      def compiler_started : Nil
        @compiler.started
      end

      def compiler_finished(event : Index::CompilerFinished) : Nil
        @compiler.finished(event, @root, @executable) do |batch|
          @published.compiler(batch).each do |uri|
            publish(uri, @documents.version(uri), @published.for(uri))
          end
        end
      end

      def compiler_failed(event : Index::CompilerFailed) : Nil
        @compiler.failed(event, @root, @executable)
      end

      def compiler_unavailable(event : Index::CompilerUnavailable) : Nil
        @compiler.unavailable(event, @root, @executable)
      end

      def linted(event : Index::LintFinished) : Nil
        return unless @lint_generations[event.uri]? == event.generation

        document = @documents[event.uri]
        return unless document.is_a?(Document::Open)

        @published.lint(event.uri, lint_diagnostics(event.outcome, document.text))
        publish(event.uri, document.version, @published.for(event.uri))
      end

      private def initialize_session(request : Protocol::Request) : Outcome
        params = DecodedParams.decode(request.params, LSProtocol::InitializeParams)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        if (root_uri = params.root_uri)
          path = Uri.to_path(root_uri.to_s)
          @root = ProjectRoot.of(path) if path.is_a?(String)
        elsif (root_path = params.root_path)
          @root = ProjectRoot.of(root_path)
        end
        @index_stdlib = Options.stdlib?(params.initialization_options)
        @semantic = Options.semantic(params.initialization_options)
        @executable = Options.compiler(params.initialization_options)
        @untyped = Options.untyped(params.initialization_options)
        @inlay = Options.inlay_hints(params.initialization_options, params.capabilities)
        @linter.configure(Options.ameba(params.initialization_options))
        defines = Options.defines(params.initialization_options)
        @macros.defines(defines)
        @compiler.defines(defines)
        @unreachable.configure(Options.dead_code?(params.initialization_options), defines)
        supported = params.capabilities.window.try(&.work_done_progress) || false
        @progress = Progress.new(@transport, supported)
        @watching = WatchedFiles.supported?(params.capabilities)
        workers = Options.workers(params.initialization_options)
        case workers
        in Int32 then @index_workers = workers
        in InvalidWorkers
          Log.info("indexWorkers must be a positive integer, not #{workers.value}")
        end

        reply(request.id, LSProtocol::InitializeResult.new(
          capabilities: LSProtocol::ServerCapabilities.new(
            text_document_sync: LSProtocol::TextDocumentSyncOptions.new(
              open_close: true,
              change: LSProtocol::TextDocumentSyncKind::Incremental,
              save: true,
            ),
            hover_provider: true,
            definition_provider: true,
            implementation_provider: true,
            type_definition_provider: true,
            references_provider: true,
            document_symbol_provider: true,
            completion_provider: LSProtocol::CompletionOptions.new(trigger_characters: [".", ":"]),
            signature_help_provider: LSProtocol::SignatureHelpOptions.new(
              trigger_characters: Signatures::TRIGGERS
            ),
            rename_provider: Options.rename(params.capabilities),
            document_highlight_provider: true,
            workspace_symbol_provider: true,
            document_formatting_provider: true,
            code_action_provider: true,
            inlay_hint_provider: @inlay.shown?,
          ),
          server_info: LSProtocol::ServerInfo.new(name: "heucristic", version: VERSION),
        ))
      end

      private def did_open(notification : Protocol::Notification) : Outcome
        params = DecodedParams.decode(notification.params, LSProtocol::DidOpenTextDocumentParams)
        return Silence.new if params.is_a?(DecodedParams::Invalid)

        text_document = params.text_document
        document = @documents.open(
          text_document.uri.to_s, text_document.version, text_document.text
        )
        @macros.opened(@documents.path(document), @root, @semantic)
        outcome = analyse(document, Immediacy::Now)
        lint(document)
        outcome
      end

      private def did_change(notification : Protocol::Notification) : Outcome
        params = DecodedParams.decode(notification.params, LSProtocol::DidChangeTextDocumentParams)
        return Silence.new if params.is_a?(DecodedParams::Invalid)

        document = @documents.change(
          params.text_document.uri.to_s, params.text_document.version, params.content_changes
        )
        case document
        in Document::Open
          analyse(document, Immediacy::AfterPause)
        in Document::Store::Missing then Silence.new
        in Document::OutOfRange
          Log.info("edit out of range at line #{document.line} in #{params.text_document.uri}")
          Silence.new
        end
      end

      private def register_watchers : Outcome
        return Silence.new unless @watching

        request = Protocol::Encoder.request(
          WatchedFiles::REGISTRATION,
          Protocol::Method::RegisterCapability,
          WatchedFiles.registration,
        )
        @transport.send(request)
        Silence.new
      end

      private def did_change_watched_files(notification : Protocol::Notification) : Outcome
        params = DecodedParams.decode(notification.params, LSProtocol::DidChangeWatchedFilesParams)
        return Silence.new if params.is_a?(DecodedParams::Invalid)

        apply_watched(@watch_queue.admit(params.changes))
        Silence.new
      end

      private def did_close(notification : Protocol::Notification) : Outcome
        params = DecodedParams.decode(notification.params, LSProtocol::DidCloseTextDocumentParams)
        return Silence.new if params.is_a?(DecodedParams::Invalid)

        uri = params.text_document.uri.to_s
        @documents.close(uri)
        @check_generations.delete(uri)
        @lint_generations.delete(uri)
        @published.forget(uri)
        publish(uri, nil, @published.for(uri))
      end

      private def analyse(document : Document::Open, immediacy : Immediacy) : Outcome
        path = @documents.path(document)
        tree = Syntax.recover(document.text.source, path)
        case tree
        in Syntax::Broken
          @published.syntax(document.uri, Diagnostics.for(tree, document.text))
        in Syntax::Recovered
          @documents.parsed(document.uri, tree.tree)
          index_document(document)
          @published.syntax(document.uri, Diagnostics.for(tree.error, document.text))
          @published.checks(document.uri, Diagnostics.none)
        in Crystal::ASTNode
          @documents.parsed(document.uri, tree)
          index_document(document)
          @published.syntax(document.uri, Diagnostics.none)
          case immediacy
          in .now?         then @published.checks(document.uri, check(path))
          in .after_pause? then schedule_check(document.uri)
          end
        end
        publish(document.uri, document.version, @published.for(document.uri))
      end

      private def schedule_check(uri : String) : Nil
        generation = (@check_generations[uri] ||= 0) + 1
        @check_generations[uri] = generation
        Fibers.detach(:check) do
          sleep CHECK_DELAY
          check_after_pause(uri, generation)
        end
      end

      private def check_after_pause(uri : String, generation : Int32) : Nil
        return unless @check_generations[uri]? == generation
        document = @documents[uri]
        return unless document.is_a?(Document::Open)

        changed = @published.checks(uri, check(@documents.path_of(uri)))
        publish(uri, document.version, @published.for(uri)) if changed
      end

      private def check(path : String) : Array(LSProtocol::Diagnostic)
        findings(path).map { |finding| Diagnostics.warning(finding) }
      end

      private def findings(path : String) : Array(Check::Finding)
        sites = @workspace.sites(path)
        return Array(Check::Finding).new unless sites
        return Array(Check::Finding).new if path.starts_with?(File.join(@root, "lib") + "/")
        return Array(Check::Finding).new if shimmed?(path)

        settled = Check::Settled.new(
          @workspace,
          @types,
          @methods.descendants,
          @macros.done?,
          @documents.dirty_paths,
          @macros.compiled_files,
          @root,
          shim_roots,
          @documents.paths,
        )
        return Array(Check::Finding).new if settled.uncompiled_file?(path)

        suite = Check::Suite.new(
          Check::Environment.new(@workspace, @types, @methods, @receiver, settled, @root)
        )
        suite.findings(sites) + untyped(sites)
      end

      private def untyped(sites : Index::Sites) : Array(Check::Finding)
        case @untyped
        in .off? then Array(Check::Finding).new
        in .on?
          roots = Untyped::Roots.new(@root, Array(String).new)
          Untyped::Inline.new(@receiver, roots).findings(sites)
        end
      end

      private def shimmed?(path : String) : Bool
        shim_roots.any? { |shim_root| path.starts_with?("#{shim_root}/") }
      end

      private def sweep : Nil
        refresh_hints
        @sweep += 1
        generation = @sweep
        paths = Array(String).new
        @workspace.each_sites { |sites| paths << sites.path }
        Fibers.detach(:sweep) do
          paths.each do |path|
            break unless generation == @sweep

            uri = Uri.from_path(path)
            changed = @published.checks(uri, check(path))
            publish(uri, @documents.version(uri), @published.for(uri)) if changed
            Fiber.yield
          end
        end
      end

      private def index_document(document : Document::Open) : Nil
        tree = @documents.tree(document.uri)
        return unless tree

        path = @documents.path(document)
        version = @workspace.crystal_version
        changed = @workspace.update(Index::Collector.collect(path, document.text, tree, version))
        @workspace.update_sites(Index::Sites.of(path, document.text, tree, version))
        @receiver.forget(path)
        return unless changed

        @caches.invalidate
      end

      private def rename(request : Protocol::Request) : Outcome
        params = DecodedParams.decode(request.params, LSProtocol::RenameParams)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        located = locate_name(params.text_document.uri.to_s, params.position)
        case located
        in Located
          @references.remembering { renamed(request.id, params, located) }
        in Answer, Syntax::NoTarget
          reply(request.id, nil)
        end
      end

      private def renamed(
        id : Protocol::Id,
        params : LSProtocol::RenameParams,
        located : Located,
      ) : Outcome
        plan = rename_plan(located, Everywhere.new)
        if plan.is_a?(Rename::Refused)
          return error(id, Protocol::Encoder::INVALID_REQUEST, plan.reason)
        end
        return reply(id, nil) if plan.is_a?(Renaming::NothingToRename)

        clash = @renaming.clash(plan, params.new_name) { |file| text_of(file) }

        edit = Rename.edits(plan.spots, params.new_name)
        if edit.is_a?(Rename::Refused)
          return error(id, Protocol::Encoder::INVALID_REQUEST, edit.reason)
        end

        return error(id, Protocol::Encoder::INVALID_REQUEST, clash.reason) if clash

        warn(Unsure.message(plan.unsure, @root))
        reply(id, edit)
      end

      private def warn(message : String?) : Nil
        return unless message

        @transport.send(Protocol::Encoder.notification(
          :show_message,
          LSProtocol::ShowMessageParams.new(
            message: message, type: LSProtocol::MessageType::Warning
          )
        ))
      end

      private def prepare_rename(request : Protocol::Request) : Outcome
        params = DecodedParams.decode(request.params, LSProtocol::PrepareRenameParams)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        located = locate_name(params.text_document.uri.to_s, params.position)
        return reply(request.id, nil) unless located.is_a?(Located)

        plan = rename_plan(located, InFile.new(located.path))
        if plan.is_a?(Rename::Refused)
          return error(request.id, Protocol::Encoder::INVALID_REQUEST, plan.reason)
        end

        return reply(request.id, nil) if plan.is_a?(Renaming::NothingToRename)

        range = RenameSpot.range_at(plan.spots, params.position)
        name = range.try { |found| written(located.text, found) }
        return reply(request.id, nil) unless range && name

        reply(request.id, LSProtocol::PrepareRenamePlaceholder.new(placeholder: name, range: range))
      end

      private def written(text : Document::Text, range : LSProtocol::Range) : String?
        from = text.offset(range.start)
        to = text.offset(range.end)
        return if from.is_a?(Document::OutOfRange) || to.is_a?(Document::OutOfRange)

        text.source.byte_slice(from, to - from)
      end

      private def highlight(request : Protocol::Request) : Outcome
        params = DecodedParams.decode(request.params, LSProtocol::DocumentHighlightParams)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        located = locate_name(params.text_document.uri.to_s, params.position)
        return reply(request.id, nil) unless located.is_a?(Located)
        return reply(request.id, nil) if @published.broken?(located.uri)

        highlights = @highlights.of(located, answer_of(located).entries)
        reply(request.id, highlights.empty? ? nil : highlights)
      end

      private def rename_plan(located : Located, extent : Extent) : Renaming::Outcome
        entries = answer_of(located).entries
        plan = @renaming.of(located, entries, @root, extent) { |file| @documents.text(file) }
        return plan unless plan.is_a?(Renaming::Plan)

        broken = broken_among(plan.spots)
        return plan unless broken

        Rename::Refused.new("#{File.basename(broken)} does not parse, fix the syntax error first")
      end

      private def text_of(path : String) : Document::Text?
        @documents.text(path) || @workspace.sites(path).try(&.text)
      end

      private def broken_among(spots : Array(RenameSpot)) : String?
        touched = spots.map { |spot| Uri.to_path(spot.location.uri.to_s) }
        @documents.each do |document|
          path = @documents.path(document)
          return path if @published.broken?(document.uri) && touched.includes?(path)
        end
        nil
      end

      private def completion(request : Protocol::Request) : Outcome
        params = DecodedParams.decode(request.params, LSProtocol::CompletionParams)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        uri = params.text_document.uri.to_s
        document = @documents[uri]
        return reply(request.id, nil) if document.is_a?(Document::Store::Missing)

        offset = document.text.offset(params.position)
        return reply(request.id, nil) if offset.is_a?(Document::OutOfRange)

        path = @documents.path(document)
        request_at = Completion::Request.new(document.text, offset, path, @sources.paths(@root))
        items = begin
          @completion.complete(request_at)
        ensure
          index_document(document)
        end
        reply(request.id, LSProtocol::CompletionList.new(is_incomplete: false, items: items))
      end

      private def signature_help(request : Protocol::Request) : Outcome
        params = DecodedParams.decode(request.params, LSProtocol::SignatureHelpParams)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        document = @documents[params.text_document.uri.to_s]
        return reply(request.id, nil) if document.is_a?(Document::Store::Missing)

        offset = document.text.offset(params.position)
        return reply(request.id, nil) if offset.is_a?(Document::OutOfRange)

        reply(request.id, @signatures.help(document.text, offset, @documents.path(document)))
      end

      private def inlay_hints(request : Protocol::Request) : Outcome
        params = DecodedParams.decode(request.params, LSProtocol::InlayHintParams)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        document = @documents[params.text_document.uri.to_s]
        return reply(request.id, nil) unless document.is_a?(Document::Open) && @inlay.shown?

        sites = @workspace.sites(@documents.path(document))
        return reply(request.id, nil) unless sites && sites.text.source == document.text.source

        lines = (params.range.start.line.to_i32 + 1)..(params.range.end.line.to_i32 + 1)
        reply(request.id, @inlay_hints.in_lines(sites, lines))
      end

      private def refresh_hints : Nil
        case @inlay
        in .off?, .on? then nil
        in .refreshed?
          @transport.send(Protocol::Encoder.request(
            InlayHints::REFRESH, Protocol::Method::InlayHintRefresh, nil
          ))
        end
      end

      private def document_symbols(request : Protocol::Request) : Outcome
        params = DecodedParams.decode(request.params, LSProtocol::DocumentSymbolParams)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        reply(request.id, @symbols.in_document(@documents.path_of(params.text_document.uri.to_s)))
      end

      private def workspace_symbols(request : Protocol::Request) : Outcome
        params = DecodedParams.decode(request.params, LSProtocol::WorkspaceSymbolParams)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        reply(request.id, @symbols.matching(params.query, @root))
      end

      private def references(request : Protocol::Request) : Outcome
        params = DecodedParams.decode(request.params, LSProtocol::ReferenceParams)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        located = locate(params.text_document.uri.to_s, params.position)
        case located
        in Located                  then referenced(request.id, params, located)
        in Answer, Syntax::NoTarget then reply(request.id, nil)
        end
      end

      private def referenced(
        id : Protocol::Id,
        params : LSProtocol::ReferenceParams,
        located : Located,
      ) : Outcome
        target = located.target
        answer = answer_of(located)
        locations = uses_of(located, answer, Everywhere.new)
        if target.is_a?(Syntax::OnVar) && !params.context.include_declaration
          declared = @references.of_local(target, located).select(&.access.declaration?)
          places = declared.map { |use| Place.of(use.location) }
          locations.reject! { |location| places.includes?(Place.of(location)) }
        end
        if params.context.include_declaration
          locations.concat(answer.entries.compact_map { |entry| @answerer.locate(entry) })
        else
          places = answer.entries.reject(Index::InstanceVar).compact_map do |entry|
            @answerer.locate(entry).try { |location| Place.of(location) }
          end
          locations.reject! { |location| places.includes?(Place.of(location)) }
        end
        reply(id, locations.empty? ? nil : locations.uniq { |location| Place.of(location) })
      end

      private def uses_of(
        located : Located,
        answer : Answer,
        extent : Extent,
      ) : Array(LSProtocol::Location)
        target = located.target
        case target
        in Syntax::OnDef, Syntax::OnCall, Syntax::OnPath, Syntax::OnAutocast
          @references.of_entries(answer.entries, extent)
        in Syntax::OnVar
          unless answer.entries.empty?
            return @references.of_entries(answer.entries, extent)
          end

          @references.of_local(target, located).map(&.location)
        in Syntax::OnInstanceVar
          owner = target.context.owner
          return Array(LSProtocol::Location).new unless owner.is_a?(Index::Identity)

          @references.assigned_or_read(target.name, owner, extent)
        in Syntax::OnLiteral, Syntax::OnRequire
          Array(LSProtocol::Location).new
        end
      end

      private def hover(request : Protocol::Request) : Outcome
        params = DecodedParams.decode(request.params, LSProtocol::HoverParams)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        located = locate(params.text_document.uri.to_s, params.position)
        case located
        in Located          then hovered(request.id, answer_of(located))
        in Answer           then hovered(request.id, located)
        in Syntax::NoTarget then reply(request.id, nil)
        end
      end

      private def hovered(id : Protocol::Id, answer : Answer) : Outcome
        sections = @answerer.sections(answer, @root)
        sections << "nothing indexed for this position" if sections.empty?

        contents = LSProtocol::MarkupContent.new(
          kind: LSProtocol::MarkupKind::Markdown, value: sections.join("\n\n---\n\n")
        )
        reply(id, LSProtocol::Hover.new(contents: contents))
      end

      private def definition(request : Protocol::Request) : Outcome
        locations_at(request, LSProtocol::DefinitionParams, &.itself)
      end

      private def implementation(request : Protocol::Request) : Outcome
        locations_at(request, LSProtocol::ImplementationParams) do |answer, target|
          Answer.of(@implementations.of(target, answer.entries))
        end
      end

      private def type_definition(request : Protocol::Request) : Outcome
        locations_at(request, LSProtocol::TypeDefinitionParams) do |answer, target|
          Answer.of(@type_definitions.of(target, answer.entries))
        end
      end

      private def locations_at(
        request : Protocol::Request,
        kind : T.class,
        & : Answer, Syntax::Target -> Answer
      ) : Outcome forall T
        params = DecodedParams.decode(request.params, kind)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        located = locate(params.text_document.uri.to_s, params.position)
        case located
        in Located
          answer = yield answer_of(located), located.target
          locations = @answerer.locations(answer, located.uri)
          reply(request.id, locations.empty? ? nil : locations)
        in Answer, Syntax::NoTarget
          reply(request.id, nil)
        end
      end

      private def locate_name(
        uri : String,
        position : LSProtocol::Position,
      ) : Located | Answer | Syntax::NoTarget
        located = locate(uri, position)
        return located unless located.is_a?(Syntax::NoTarget) && position.character > 0

        before = LSProtocol::Position.new(
          line: position.line, character: position.character - 1
        )
        locate(uri, before)
      end

      private def locate(
        uri : String,
        position : LSProtocol::Position,
      ) : Located | Answer | Syntax::NoTarget
        document = @documents[uri]
        return Answer.note("document is not open") if document.is_a?(Document::Store::Missing)
        tree = @documents.tree(uri)
        return Answer.note("the file has never parsed, fix the syntax error first") unless tree

        point = document.text.point(position)
        return Answer.note("position is outside the document") if point.is_a?(Document::OutOfRange)

        path = @documents.path(document)
        found = Syntax::Cursor.find(
          tree, point, path, @workspace.crystal_version, document.text
        )
        case found
        in Syntax::NoTarget then found
        in Syntax::Target   then Located.new(uri, tree, document.text, path, found)
        end
      end

      private def answer_of(located : Located) : Answer
        @answerer.answer(located.target, located.path, located.text, @root)
      end

      private def did_save(notification : Protocol::Notification) : Outcome
        params = DecodedParams.decode(notification.params, LSProtocol::DidSaveTextDocumentParams)
        return Silence.new if params.is_a?(DecodedParams::Invalid)

        uri = params.text_document.uri.to_s
        @documents.saved(uri)
        @macros.saved(@root, @semantic)
        @compiler.start(@root, @executable)
        @published.forget_unreachable(uri)
        publish(uri, @documents.version(uri), @published.for(uri))
        document = @documents[uri]
        lint(document) if document.is_a?(Document::Open)
        @unreachable_generation += 1
        @unreachable.start(@root, @executable || Compiler::DEFAULT, @unreachable_generation)
        Silence.new
      end

      private def publish(
        uri : String,
        version : Int32?,
        diagnostics : Array(LSProtocol::Diagnostic),
      ) : Outcome
        params = LSProtocol::PublishDiagnosticsParams.new(
          diagnostics: diagnostics, uri: URI.parse(uri), version: version
        )
        @transport.send(
          Protocol::Encoder.notification(Protocol::Method::PublishDiagnostics, params)
        )
        Silence.new
      end

      def unreachable(event : Index::UnreachableFinished) : Nil
        return unless event.generation == @unreachable_generation

        outcome = event.outcome
        case outcome
        in Check::UnreachableFailed
          Log.info("unreachable: #{outcome.reason}")
        in Check::UnreachableFindings
          touched = @published.unreachable(unreachable_batch(outcome, event.root))
          touched.each { |uri| publish(uri, @documents.version(uri), @published.for(uri)) }
        end
      end

      private def unreachable_batch(
        findings : Check::UnreachableFindings,
        root : String,
      ) : Published::Batch
        batch = Published::Batch.new
        findings.findings.each do |finding|
          uri = Uri.from_path(File.expand_path(finding.path, root))
          (batch[uri] ||= Array(LSProtocol::Diagnostic).new) << Diagnostics.unreachable(finding)
        end
        batch
      end

      private def lint(document : Document::Open) : Nil
        uri = document.uri
        generation = (@lint_generations[uri]? || 0) + 1
        @lint_generations[uri] = generation
        @linter.start(uri, @documents.path(document), @root, generation)
      end

      private def lint_diagnostics(
        outcome : Check::LintOutcome,
        text : Document::Text,
      ) : Array(LSProtocol::Diagnostic)
        case outcome
        in Check::LintFindings then outcome.issues.map { |issue| Diagnostics.lint(issue, text) }
        in Check::LintFailed
          Log.info("ameba: #{outcome.reason}")
          Diagnostics.none
        end
      end

      private def formatting(request : Protocol::Request) : Outcome
        params = DecodedParams.decode(request.params, LSProtocol::DocumentFormattingParams)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        document = @documents[params.text_document.uri.to_s]
        return reply(request.id, no_edits) unless document.is_a?(Document::Open)

        formatted = Formatter.format(@executable || Compiler::DEFAULT, document.text.source)
        case formatted
        in FormatUnchanged then reply(request.id, no_edits)
        in FormatFailed
          Log.info("format: #{formatted.reason}")
          reply(request.id, no_edits)
        in FormatFormatted
          range = whole_document(document.text)
          return reply(request.id, no_edits) unless range

          reply(request.id, [LSProtocol::TextEdit.new(range: range, new_text: formatted.text)])
        end
      end

      private def code_action(request : Protocol::Request) : Outcome
        params = DecodedParams.decode(request.params, LSProtocol::CodeActionParams)
        return invalid(request.id, params) if params.is_a?(DecodedParams::Invalid)

        uri = params.text_document.uri.to_s
        document = @documents[uri]
        return reply(request.id, no_actions) unless document.is_a?(Document::Open)

        actions = fixes(document, params.range).compact_map { |fix| action(fix, document) }
        lint_fix(uri, document).try { |fix| actions << fix }
        reply(request.id, actions)
      end

      private def fixes(document : Document::Open, range : LSProtocol::Range) : Array(Fix)
        sites = @workspace.sites(@documents.path(document))
        return Array(Fix).new if sites.nil? || @published.broken?(document.uri)

        found = findings(sites.path).select do |finding|
          finding.span.start_line <= range.end.line && finding.span.end_line >= range.start.line
        end
        fixes = @fixes.for_findings(found, sites)
        @fixes.return_type(sites, range.start.line.to_i32 + 1).try { |fix| fixes << fix }
        fixes
      end

      private def action(fix : Fix, document : Document::Open) : LSProtocol::CodeAction?
        edit = text_edit(fix.change, document.text)
        return unless edit

        changes = {URI.parse(document.uri) => [edit]}
        case fix
        in QuickFix
          LSProtocol::CodeAction.new(
            title: fix.title,
            kind: "quickfix",
            edit: LSProtocol::WorkspaceEdit.new(changes: changes),
            diagnostics: fix.findings.map { |finding| Diagnostics.warning(finding) },
          )
        in Rewrite
          LSProtocol::CodeAction.new(
            title: fix.title,
            kind: "refactor.rewrite",
            edit: LSProtocol::WorkspaceEdit.new(changes: changes),
          )
        end
      end

      private def text_edit(change : Change, text : Document::Text) : LSProtocol::TextEdit?
        case change
        in Replacement
          LSProtocol::TextEdit.new(range: change.span.to_range, new_text: change.text)
        in Insertion
          at = text.position(change.at)
          return if at.is_a?(Document::OutOfRange)

          range = LSProtocol::Range.new(start: at, end: at)
          LSProtocol::TextEdit.new(range: range, new_text: change.text)
        end
      end

      private def lint_fix(uri : String, document : Document::Open) : LSProtocol::CodeAction?
        return unless @published.linted?(uri)

        executable = @linter.executable(@root)
        return unless executable

        fixed = Fixer.fix(executable, @root, document.text.source)
        case fixed
        in FixUnchanged then nil
        in FixFailed    then Log.info("ameba fix: #{fixed.reason}")
        in FixApplied
          whole_document(document.text).try { |range| fix_all(uri, range, fixed.text) }
        end
      end

      private def fix_all(
        uri : String,
        range : LSProtocol::Range,
        text : String,
      ) : LSProtocol::CodeAction
        edit = LSProtocol::TextEdit.new(range: range, new_text: text)
        LSProtocol::CodeAction.new(
          title: "Fix ameba issues in this file",
          kind: "quickfix",
          edit: LSProtocol::WorkspaceEdit.new(changes: {URI.parse(uri) => [edit]}),
        )
      end

      private def no_actions : Array(LSProtocol::CodeAction)
        Array(LSProtocol::CodeAction).new
      end

      private def no_edits : Array(LSProtocol::TextEdit)
        Array(LSProtocol::TextEdit).new
      end

      private def whole_document(text : Document::Text) : LSProtocol::Range?
        last = text.point_at(text.source.bytesize)
        return unless last.is_a?(Document::Point)

        span = text.span(Document::Point.new(1, 1), last)
        span.is_a?(Document::Span) ? span.to_range : nil
      end

      private def reply(id : Protocol::Id, result : T) : Reply forall T
        Reply.new(Protocol::Encoder.result(id, result))
      end

      private def error(id : Protocol::Id, code : Int32, message : String) : Reply
        Reply.new(Protocol::Encoder.error(id, code, message))
      end

      private def invalid(id : Protocol::Id, failure : DecodedParams::Invalid) : Reply
        error(id, Protocol::Encoder::INVALID_PARAMS, failure.reason)
      end

      private def apply_watched(changes : Array(LSProtocol::FileEvent)) : Nil
        return if changes.empty?

        change = @watched.apply(
          changes, @documents.paths, shim_roots, @root, @workspace.crystal_version
        )
        change.deleted.each do |path|
          uri = Uri.from_path(path)
          @published.forget(uri)
          publish(uri, nil, @published.for(uri))
        end
        sweep if change.touched
      end

      private def install(
        files : Array(Index::File),
        shims : Array(Index::File),
        sites : Array(Index::Sites),
      ) : Nil
        @shims.replace_all(shims)
        @workspace.replace_all(files)
        @workspace.replace_sites(sites)
      end
    end
  end
end
