require "../document/point"

module Heucristic
  module Server
    record Insertion, at : Document::Point, text : String

    record QuickFix, title : String, insertion : Insertion, findings : Array(Check::Finding)
    record Rewrite, title : String, insertion : Insertion

    alias Fix = QuickFix | Rewrite
  end
end
