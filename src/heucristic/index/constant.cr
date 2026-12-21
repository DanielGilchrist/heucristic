require "../document/span"
require "../syntax/type"
require "./evident"
require "./identity"
require "./shared_record"

module Heucristic
  module Index
    shared_record Constant,
      identity : Identity,
      path : String,
      name_span : Document::Span,
      value : String | ImplicitValue,
      type : Syntax::Type | Evident::NotEvident,
      expression : Crystal::ASTNode? do
      delegate name, to: identity

      record ImplicitValue
    end
  end
end
