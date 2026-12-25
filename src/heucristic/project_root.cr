module Heucristic
  module ProjectRoot
    def self.of(written : String) : String
      Path[File.expand_path(written)].normalize.to_s
    end
  end
end
