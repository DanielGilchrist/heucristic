struct Int
  def <=>(other : BigInt) : Int32
  end
end

struct Float
  def <=>(other : BigInt) : Int32?
  end

  def <=>(other : BigFloat) : Int32?
  end
end

struct BigInt
  def <=>(other : BigInt) : Int32
  end

  def <=>(other : Int) : Int32
  end
end
