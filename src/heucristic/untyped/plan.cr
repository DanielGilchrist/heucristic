module Heucristic
  module Untyped
    record NoBaseline
    record AgainstBaseline, path : String
    record UpdateBaseline, path : String

    alias Plan = NoBaseline | AgainstBaseline | UpdateBaseline
  end
end
