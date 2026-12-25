struct Range(B, E)
  def map(&block : B -> U) : Array(U) forall U
  end
end

struct Range(B, E)
  def ==(other : Range) : Bool
  end
end

struct Range(B, E)
  def each : Iterator(B)
  end

  def reverse_each : Iterator(E)
  end

  def cycle : Iterator(B)
  end

  def covers?(value) : Bool
  end

  def ===(value) : Bool
  end

  def sample(random : Random? = nil) : B
  end

  def sample(n : Int, random : Random? = nil) : Array(B)
  end
end
