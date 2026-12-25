class Deque(T)
  def push(value : T) : self
  end

  def <<(value : T) : self
  end

  def shift? : T?
  end
end

class Deque(T)
  def clear : self
  end

  def shift : T
  end

  def shift(& : -> U) : T | U forall U
  end
end

class Deque(T)
  def ==(other : Deque) : Bool
  end
end

class Deque(T)
  def self.new(size : Int, & : Int32 -> T) : Deque(T)
  end

  def self.new(array : Array(T)) : Deque(T)
  end
end
