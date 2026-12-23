require "../document/span"
require "./remedy"
require "./rule"

module Heucristic
  module Check
    record Finding,
      rule : Rule,
      message : String,
      span : Document::Span,
      remedy : Remedy = NoRemedy.new
  end
end
