require "json"
require "../../src/heucristic/protocol/method"
require "../../src/heucristic/server/notice"
require "../../src/heucristic/server/stage"
require "../../src/heucristic/protocol/framing"
require "../../src/heucristic/protocol/decoder"
require "../../src/heucristic/protocol/encoder"

class LspClient
  DEFAULT_TIMEOUT = 5.seconds

  alias PositionParams = Hash(String, Hash(String, String) | Hash(String, Int32))

  getter notifications : Channel(Heucristic::Protocol::Notification)
  getter requests : Channel(Heucristic::Protocol::Request)

  def self.in_process : LspClient
    client_reader, server_writer = IO.pipe
    server_reader, client_writer = IO.pipe
    server = Heucristic::Server::Loop.new(server_reader, server_writer)
    spawn { server.run }
    new(client_reader, client_writer)
  end

  def initialize(@input : IO, @output : IO) : Nil
    @next_id = 0_i64
    @responses = Channel(Heucristic::Protocol::Response).new(16)
    @notifications = Channel(Heucristic::Protocol::Notification).new(256)
    @requests = Channel(Heucristic::Protocol::Request).new(16)
    spawn { pump }
  end

  def request(
    method : Heucristic::Protocol::Method,
    params : T,
  ) : Heucristic::Protocol::Response forall T
    request_raw(method.wire, params)
  end

  def request_raw(method : String, params : T) : Heucristic::Protocol::Response forall T
    id = (@next_id += 1)
    write(Heucristic::Protocol::Encoder.request(id, method, params))
    await_response(id)
  end

  def notify(method : Heucristic::Protocol::Method, params : T) : Nil forall T
    write(Heucristic::Protocol::Encoder.notification(method, params))
  end

  def initialize!(
    root : String,
    stdlib : Bool = false,
    progress : Bool = false,
    semantic : String? = nil,
    compiler : String? = nil,
    ameba : String | Bool | Nil = nil,
    dead_code : Bool? = nil,
    defines : Array(String)? = nil,
    watch_files : Bool = false,
    untyped : Bool? = nil,
    inlay_hints : Bool? = nil,
    refresh_hints : Bool = false,
    prepare_rename : Bool = false,
  ) : Heucristic::Protocol::Response
    options = Hash(String, Bool | String | Array(String)).new
    options["stdlib"] = stdlib
    options["semantic"] = semantic if semantic
    options["compiler"] = compiler if compiler
    options["ameba"] = ameba unless ameba.nil?
    options["deadCode"] = dead_code unless dead_code.nil?
    options["untyped"] = untyped unless untyped.nil?
    options["inlayHints"] = inlay_hints unless inlay_hints.nil?
    options["defines"] = defines unless defines.nil?
    response = request(:initialize, {
      "processId"    => nil,
      "rootUri"      => "file://#{root}",
      "capabilities" => {
        "textDocument" => {"rename" => {"prepareSupport" => prepare_rename}},
        "window"       => {"workDoneProgress" => progress},
        "workspace"    => {
          "didChangeWatchedFiles" => {"dynamicRegistration" => watch_files},
          "inlayHint"             => {"refreshSupport" => refresh_hints},
        },
      },
      "initializationOptions" => options,
    })
    notify(:initialized, Hash(String, String).new)
    response
  end

  def open(uri : String, text : String, version : Int32 = 1) : Nil
    notify(:did_open, {
      "textDocument" => {
        "uri" => uri, "languageId" => "crystal", "version" => version, "text" => text,
      },
    })
  end

  def change(uri : String, version : Int32, changes : Array(T)) : Nil forall T
    notify(:did_change, {
      "textDocument"   => {"uri" => uri, "version" => version},
      "contentChanges" => changes,
    })
  end

  def save(uri : String) : Nil
    notify(:did_save, {"textDocument" => {"uri" => uri}})
  end

  def hover(uri : String, line : Int32, character : Int32) : Heucristic::Protocol::Response
    request(:hover, position_params(uri, line, character))
  end

  def references(
    uri : String,
    line : Int32,
    character : Int32,
    include_declaration : Bool = false,
  ) : Heucristic::Protocol::Response
    request(:references, {
      "textDocument" => {"uri" => uri},
      "position"     => {"line" => line, "character" => character},
      "context"      => {"includeDeclaration" => include_declaration},
    })
  end

  def completion(uri : String, line : Int32, character : Int32) : Heucristic::Protocol::Response
    request(:completion, {
      "textDocument" => {"uri" => uri},
      "position"     => {"line" => line, "character" => character},
    })
  end

  def signature_help(uri : String, line : Int32, character : Int32) : Heucristic::Protocol::Response
    request(:signature_help, position_params(uri, line, character))
  end

  def inlay_hints(uri : String, first : Int32, last : Int32) : Heucristic::Protocol::Response
    request(:inlay_hint, {
      "textDocument" => {"uri" => uri},
      "range"        => {
        "start" => {"line" => first, "character" => 0}, "end" => {"line" => last, "character" => 0},
      },
    })
  end

  def rename(
    uri : String,
    line : Int32,
    character : Int32,
    new_name : String,
  ) : Heucristic::Protocol::Response
    request(:rename, {
      "textDocument" => {"uri" => uri},
      "position"     => {"line" => line, "character" => character},
      "newName"      => new_name,
    })
  end

  def document_symbols(uri : String) : Heucristic::Protocol::Response
    request(:document_symbol, {"textDocument" => {"uri" => uri}})
  end

  def workspace_symbols(query : String) : Heucristic::Protocol::Response
    request(:workspace_symbol, {"query" => query})
  end

  def definition(uri : String, line : Int32, character : Int32) : Heucristic::Protocol::Response
    request(:definition, position_params(uri, line, character))
  end

  def implementation(uri : String, line : Int32, character : Int32) : Heucristic::Protocol::Response
    request(:implementation, position_params(uri, line, character))
  end

  def type_definition(
    uri : String,
    line : Int32,
    character : Int32,
  ) : Heucristic::Protocol::Response
    request(:type_definition, position_params(uri, line, character))
  end

  def prepare_rename(
    uri : String,
    line : Int32,
    character : Int32,
  ) : Heucristic::Protocol::Response
    request(:prepare_rename, position_params(uri, line, character))
  end

  def highlights(uri : String, line : Int32, character : Int32) : Heucristic::Protocol::Response
    request(:document_highlight, position_params(uri, line, character))
  end

  def shutdown : Nil
    request(:shutdown, nil)
    notify(:exit, nil)
  end

  def await_notification(
    notice : Heucristic::Server::Notice,
    timeout : Time::Span = DEFAULT_TIMEOUT,
  ) : Heucristic::Protocol::Notification
    await_notification(notice.method, timeout)
  end

  def await_notification(
    method : Heucristic::Protocol::Method,
    timeout : Time::Span = DEFAULT_TIMEOUT,
  ) : Heucristic::Protocol::Notification
    await_notification(method.wire, timeout)
  end

  def await_stage(
    notice : Heucristic::Server::Notice,
    stage : Heucristic::Server::Stage,
    timeout : Time::Span = DEFAULT_TIMEOUT,
  ) : Heucristic::Protocol::Notification
    loop do
      notification = await_notification(notice, timeout)
      return notification if Heucristic::Server::Stage.read(notification.params) == stage
    end
  end

  def await_request(timeout : Time::Span = DEFAULT_TIMEOUT) : Heucristic::Protocol::Request
    select
    when request = @requests.receive
      request
    when timeout(timeout)
      raise "timed out waiting for a request from the server"
    end
  end

  def await_diagnostics(timeout : Time::Span = DEFAULT_TIMEOUT) : Heucristic::Protocol::Notification
    await_notification(:publish_diagnostics, timeout)
  end

  def await_diagnostics(
    uri : String,
    timeout : Time::Span = DEFAULT_TIMEOUT,
    & : Array(JSON::Any) -> Bool
  ) : Array(JSON::Any)
    deadline = Time.instant + timeout
    loop do
      remaining = deadline - Time.instant
      raise "timed out waiting for diagnostics on #{uri}" if remaining <= Time::Span.zero

      published = await_diagnostics(remaining)
      next unless published.params.try(&.["uri"].as_s) == uri

      diagnostics = published.params.try(&.["diagnostics"].as_a) || Array(JSON::Any).new
      return diagnostics if yield diagnostics
    end
  end

  def notifications_until_diagnostics(uri : String) : Array(Heucristic::Protocol::Notification)
    earlier = Array(Heucristic::Protocol::Notification).new
    loop do
      notification = @notifications.receive
      earlier << notification
      next unless notification.method == LSProtocol::TEXT_DOCUMENT_PUBLISH_DIAGNOSTICS

      return earlier if notification.params.try(&.["uri"].as_s) == uri
    end
  end

  private def await_notification(
    method : String,
    timeout : Time::Span = DEFAULT_TIMEOUT,
  ) : Heucristic::Protocol::Notification
    deadline = Time.instant + timeout
    loop do
      remaining = deadline - Time.instant
      raise "timed out waiting for #{method}" if remaining <= Time::Span.zero

      select
      when notification = @notifications.receive
        return notification if notification.method == method
      when timeout(remaining)
        raise "timed out waiting for #{method}"
      end
    end
  end

  private def position_params(uri : String, line : Int32, character : Int32) : PositionParams
    {"textDocument" => {"uri" => uri}, "position" => {"line" => line, "character" => character}}
  end

  private def await_response(id : Int64) : Heucristic::Protocol::Response
    select
    when response = @responses.receive
      raise "response id mismatch: wanted #{id}, got #{response.id}" unless response.id == id
      response
    when timeout(DEFAULT_TIMEOUT)
      raise "timed out waiting for response #{id}"
    end
  end

  private def write(body : String) : Nil
    written = Heucristic::Protocol::Framing.write(@output, body)
    raise written.reason if written.is_a?(Heucristic::Protocol::Framing::Disconnected)
  end

  private def pump : Nil
    loop do
      frame = Heucristic::Protocol::Framing.read(@input)
      break unless frame.is_a?(String)

      case (message = Heucristic::Protocol::Decoder.decode(frame))
      in Heucristic::Protocol::Response     then @responses.send(message)
      in Heucristic::Protocol::Notification then @notifications.send(message)
      in Heucristic::Protocol::Request      then @requests.send(message)
      in Heucristic::Protocol::Unparseable
        raise "server sent unparseable message: #{message.reason}"
      end
    end
  end
end
