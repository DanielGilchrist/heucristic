struct Int
  def ~ : self
  end

  def ===(char : Char) : Bool
  end
end

struct Int
  def times : Iterator(self)
  end

  def upto(to) : Iterator(self)
  end

  def downto(to) : Iterator(self)
  end
end

struct Int
  def //(other : Int::Primitive) : self
  end

  def %(other : Int) : self
  end

  def >>(count : Int) : self
  end

  def <<(count : Int) : self
  end
end

struct Int
  def tdiv(other : Int) : self
  end

  def tdivmod(other : Int) : {self, self}
  end

  def remainder(other : Int) : self
  end

  def bit(bit) : self
  end

  def lcm(other : Int) : self
  end
end
