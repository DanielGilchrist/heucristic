require "lsprotocol"
require "../syntax/access"

module Heucristic
  module Server
    record PlacedUse, location : LSProtocol::Location, access : Syntax::Access
  end
end
