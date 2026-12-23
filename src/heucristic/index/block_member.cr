require "./identity"

module Heucristic
  module Index
    record BlockMember, identity : Identity, macro_name : String, path : String
  end
end
