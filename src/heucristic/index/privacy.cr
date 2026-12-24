require "./file_privacy"
require "./generated_privacy"

module Heucristic
  module Index
    alias Privacy = FilePrivacy | GeneratedPrivacy
  end
end
