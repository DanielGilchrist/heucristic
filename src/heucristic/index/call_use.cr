require "./sites"

module Heucristic
  module Index
    record CallUse, sites : Sites, site : Syntax::Uses::CallSite do
      delegate call, context, to: site
    end
  end
end
