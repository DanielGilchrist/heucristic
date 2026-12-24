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

struct Pointer(T)
  def copy_from(source : Pointer(T), count : Int) : self
  end

  def copy_from(source : Pointer(NoReturn), count : Int) : self
  end

  def copy_to(target : Pointer, count : Int) : self
  end

  def move_from(source : Pointer(T), count : Int) : self
  end

  def move_from(source : Pointer(NoReturn), count : Int) : self
  end

  def self.malloc(size : Int = 1) : self
  end
end
