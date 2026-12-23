require "compiler/crystal/syntax"
require "../index/def"
require "../index/owner"

module Heucristic
  module Check
    record NoRemedy
    record AddBranches, node : Crystal::Case, patterns : Array(String)
    record ImplementDef, type : Index::Identity, name_span : Document::Span, definition : Index::Def

    alias Remedy = NoRemedy | AddBranches | ImplementDef
  end
end
