require "./identity"

module Heucristic
  module Index
    record BlockType, identity : Identity, macro_name : String, path : String
  end
end
