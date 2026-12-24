require "../document/point"
require "../document/span"

module Heucristic
  module Server
    record Insertion, at : Document::Point, text : String

    record Replacement, span : Document::Span, text : String

    alias Change = Insertion | Replacement

    record QuickFix, title : String, change : Change, findings : Array(Check::Finding)
    record Rewrite, title : String, change : Change

    alias Fix = QuickFix | Rewrite
  end
end
