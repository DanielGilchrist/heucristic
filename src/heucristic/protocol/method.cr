require "lsprotocol"
require "./markup_kind"

module Heucristic
  module Protocol
    enum Method
      Initialize
      Initialized
      Shutdown
      Exit
      DidOpen
      DidChange
      DidClose
      DidSave
      DidChangeWatchedFiles
      PublishDiagnostics
      ShowMessage
      Hover
      Definition
      Implementation
      TypeDefinition
      References
      DocumentSymbol
      Completion
      SignatureHelp
      Rename
      PrepareRename
      DocumentHighlight
      InlayHint
      InlayHintRefresh
      WorkspaceSymbol
      DocumentFormatting
      CodeAction
      Progress
      WorkDoneProgressCreate
      RegisterCapability

      def self.from_wire(name : String) : Method?
        each { |method| return method if method.wire == name }
        nil
      end

      def wire : String
        case self
        in .initialize?                then LSProtocol::INITIALIZE
        in .initialized?               then LSProtocol::INITIALIZED
        in .shutdown?                  then LSProtocol::SHUTDOWN
        in .exit?                      then LSProtocol::EXIT
        in .did_open?                  then LSProtocol::TEXT_DOCUMENT_DID_OPEN
        in .did_change?                then LSProtocol::TEXT_DOCUMENT_DID_CHANGE
        in .did_close?                 then LSProtocol::TEXT_DOCUMENT_DID_CLOSE
        in .did_save?                  then LSProtocol::TEXT_DOCUMENT_DID_SAVE
        in .did_change_watched_files?  then LSProtocol::WORKSPACE_DID_CHANGE_WATCHED_FILES
        in .publish_diagnostics?       then LSProtocol::TEXT_DOCUMENT_PUBLISH_DIAGNOSTICS
        in .show_message?              then LSProtocol::WINDOW_SHOW_MESSAGE
        in .hover?                     then LSProtocol::TEXT_DOCUMENT_HOVER
        in .definition?                then LSProtocol::TEXT_DOCUMENT_DEFINITION
        in .implementation?            then LSProtocol::TEXT_DOCUMENT_IMPLEMENTATION
        in .type_definition?           then LSProtocol::TEXT_DOCUMENT_TYPE_DEFINITION
        in .references?                then LSProtocol::TEXT_DOCUMENT_REFERENCES
        in .document_symbol?           then LSProtocol::TEXT_DOCUMENT_DOCUMENT_SYMBOL
        in .completion?                then LSProtocol::TEXT_DOCUMENT_COMPLETION
        in .signature_help?            then LSProtocol::TEXT_DOCUMENT_SIGNATURE_HELP
        in .rename?                    then LSProtocol::TEXT_DOCUMENT_RENAME
        in .prepare_rename?            then LSProtocol::TEXT_DOCUMENT_PREPARE_RENAME
        in .document_highlight?        then LSProtocol::TEXT_DOCUMENT_DOCUMENT_HIGHLIGHT
        in .inlay_hint?                then LSProtocol::TEXT_DOCUMENT_INLAY_HINT
        in .inlay_hint_refresh?        then LSProtocol::WORKSPACE_INLAY_HINT_REFRESH
        in .workspace_symbol?          then LSProtocol::WORKSPACE_SYMBOL
        in .document_formatting?       then LSProtocol::TEXT_DOCUMENT_FORMATTING
        in .code_action?               then LSProtocol::TEXT_DOCUMENT_CODE_ACTION
        in .progress?                  then LSProtocol::PROGRESS
        in .work_done_progress_create? then LSProtocol::WINDOW_WORK_DONE_PROGRESS_CREATE
        in .register_capability?       then LSProtocol::CLIENT_REGISTER_CAPABILITY
        end
      end
    end
  end
end
