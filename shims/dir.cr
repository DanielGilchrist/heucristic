class Dir
  def self.each_child(dirname : Path | String, & : String ->) : Nil
  end
end

class Dir
  def self.cd(path : Path | String, & : -> U) : U forall U
  end
end
