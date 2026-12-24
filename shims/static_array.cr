struct StaticArray(T, N)
  def self.new(& : Int32 -> T) : self
  end

  def self.new(value : T) : self
  end
end

struct StaticArray(T, N)
  def ==(other : StaticArray) : Bool
  end

  def ==(other) : Bool
  end
end
