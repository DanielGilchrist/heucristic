class Dir
  def self.each_child(dirname : Path | String, & : String ->) : Nil
  end
end

class Dir
  def self.cd(path : Path | String, & : -> U) : U forall U
  end
end

class Dir
  def self.glob(*patterns : Path | String, match : File::MatchOptions = File::MatchOptions.glob_default, follow_symlinks : Bool = false, &block : String -> _) : Nil
  end

  def self.glob(patterns : Enumerable, match : File::MatchOptions = File::MatchOptions.glob_default, follow_symlinks : Bool = false, &block : String -> _) : Nil
  end

  def self.glob(*patterns : Path | String, match_hidden, follow_symlinks = false, &block : String -> _) : Nil
  end

  def self.glob(patterns : Enumerable, match_hidden, follow_symlinks = false, &block : String -> _) : Nil
  end
end

class Dir
  def self.open(path : Path | String, & : Dir -> U) : U forall U
  end
end
