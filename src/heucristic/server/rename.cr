require "lsprotocol"
require "./rename_spot"

module Heucristic
  module Server
    module Rename
      record Refused, reason : String

      METHOD_NAME   = /\A[A-Za-z_][A-Za-z0-9_]*[?!=]?\z/
      BARE_NAME     = /\A[A-Za-z_][A-Za-z0-9_]*\z/
      VARIABLE_NAME = /\A@{1,2}[A-Za-z_][A-Za-z0-9_]*\z/
      TYPE_NAME     = /\A[A-Z][A-Za-z0-9_]*\z/

      def self.edits(
        spots : Array(RenameSpot),
        new_name : String,
      ) : LSProtocol::WorkspaceEdit | Refused
        changes = Hash(URI, Array(LSProtocol::TextEdit)).new
        spots.each do |spot|
          written = spot.form.written(new_name)
          unless spot.form.valid?(written)
            kind = spot.form.constant? ? "type name" : "name"
            return Refused.new("#{new_name} is not a valid #{kind}")
          end

          edits = changes[spot.location.uri] ||= Array(LSProtocol::TextEdit).new
          edits << LSProtocol::TextEdit.new(range: spot.location.range, new_text: written)
        end
        changes.each_value do |edits|
          edits.uniq! { |edit| {edit.range.start.line, edit.range.start.character} }
          edits.sort_by! { |edit| {edit.range.start.line, edit.range.start.character} }
        end
        LSProtocol::WorkspaceEdit.new(changes: changes)
      end
    end
  end
end
