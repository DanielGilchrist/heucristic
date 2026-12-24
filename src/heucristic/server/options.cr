require "json"
require "lsprotocol"
require "../index/loader"
require "./inlay_setting"
require "./linter"
require "./linter_auto"
require "./linter_configured"
require "./linter_disabled"
require "./invalid_workers"
require "./linter_setting"
require "./untyped_warnings"

module Heucristic
  module Server
    module Options
      extend self

      def semantic(raw : JSON::Any?) : String?
        field(raw, "semantic").try(&.as_s?)
      end

      def compiler(raw : JSON::Any?) : String?
        field(raw, "compiler").try(&.as_s?)
      end

      def ameba(raw : JSON::Any?) : LinterSetting
        value = field(raw, "ameba")
        return LinterAuto.new unless value

        case value.raw
        when false then LinterDisabled.new
        else
          executable = value.as_s?
          executable ? LinterConfigured.new(executable) : LinterAuto.new
        end
      end

      def defines(raw : JSON::Any?) : Array(String)
        listed = field(raw, "defines").try(&.as_a?)
        return Array(String).new unless listed

        listed.compact_map(&.as_s?)
      end

      def dead_code?(raw : JSON::Any?) : Bool
        field(raw, "deadCode").try(&.as_bool?) || false
      end

      def untyped(raw : JSON::Any?) : UntypedWarnings
        field(raw, "untyped").try(&.as_bool?) ? UntypedWarnings::On : UntypedWarnings::Off
      end

      def inlay_hints(
        raw : JSON::Any?,
        capabilities : LSProtocol::ClientCapabilities,
      ) : InlaySetting
        return InlaySetting::Off unless field(raw, "inlayHints").try(&.as_bool?)

        supported = capabilities.workspace.try(&.inlay_hint).try(&.refresh_support)
        supported ? InlaySetting::Refreshed : InlaySetting::On
      end

      def rename(
        capabilities : LSProtocol::ClientCapabilities,
      ) : Bool | LSProtocol::RenameOptions
        supported = capabilities.text_document.try(&.rename).try(&.prepare_support)
        supported ? LSProtocol::RenameOptions.new(prepare_provider: true) : true
      end

      def stdlib?(raw : JSON::Any?) : Bool
        value = field(raw, "stdlib").try(&.as_bool?)
        value.nil? ? true : value
      end

      def workers(raw : JSON::Any?) : Int32 | InvalidWorkers
        value = field(raw, "indexWorkers")
        return Index::Loader::DEFAULT_WORKERS unless value

        count = value.as_i?
        count && count > 0 ? count : InvalidWorkers.new(value.to_json)
      end

      private def field(raw : JSON::Any?, name : String) : JSON::Any?
        raw.try(&.as_h?).try(&.[name]?)
      end
    end
  end
end
