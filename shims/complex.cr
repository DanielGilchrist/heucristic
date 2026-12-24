struct Complex
  def ==(other : Complex) : Bool
  end

  def ==(other : Number) : Bool
  end

  def ==(other) : Bool
  end
end

struct Number
  def ==(other : Complex) : Bool
  end
end
