require "compiler/crystal/syntax"
require "../index/def"
require "../index/owner"
require "../syntax/context"

module Heucristic
  module Check
    record NoRemedy
    record AddBranches, node : Crystal::Case, patterns : Array(String)
    record ImplementDef, type : Index::Identity, name_span : Document::Span, definition : Index::Def

    record Respell, call : Crystal::Call, context : Syntax::Context

    alias Remedy = NoRemedy | AddBranches | ImplementDef | Respell
  end
end
