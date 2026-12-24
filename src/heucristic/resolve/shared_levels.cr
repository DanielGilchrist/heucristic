require "../index/identity"

module Heucristic
  module Resolve
    record SharedLevels,
      levels : Set(Index::Identity),
      classes : Set(Index::Identity),
      extended : Array(Index::Identity),
      constructed : Array(Index::Identity)
  end
end
