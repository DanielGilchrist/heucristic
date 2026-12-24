require "./invalid"

module Probe
  record Hover
  record Definition
  record Implementation
  record TypeDefinition
  record Both
  record References
  record Complete
  record Signature
  record Symbols
  record Prepare
  record Highlight
  record Rename, name : String
  record Workspace, query : String

  alias Action = Hover | Definition | Implementation | TypeDefinition | Both | References |
                 Complete | Signature | Symbols | Rename | Prepare |
                 Highlight | Workspace

  module Actions
    extend self

    def parse(text : String) : Action | Invalid
      case text
      when "hover"          then Hover.new
      when "definition"     then Definition.new
      when "implementation" then Implementation.new
      when "type"           then TypeDefinition.new
      when "both"           then Both.new
      when "references"     then References.new
      when "complete"       then Complete.new
      when "signature"      then Signature.new
      when "prepare"        then Prepare.new
      when "highlight"      then Highlight.new
      when "symbols"        then Symbols.new
      else
        if text.starts_with?("rename:")
          Rename.new(text.lchop("rename:"))
        elsif text.starts_with?("workspace:")
          Workspace.new(text.lchop("workspace:"))
        else
          Invalid.new
        end
      end
    end
  end
end
