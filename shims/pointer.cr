struct Pointer(T)
  def [](offset) : T
  end
end

struct Pointer(T)
  def self.null : self
  end

  def +(other : Int) : self
  end

  def -(other : Int) : self
  end

  def []=(offset, value : T) : T
  end
end
