struct Slice(T)
  def index(object, offset : Int = 0) : Int32?
  end
end

struct Slice(T)
  def self.new(size : Int, *, read_only = false) : Slice(T)
  end

  def self.new(size : Int, *, read_only = false, & : Int32 -> T) : Slice(T)
  end

  def self.new(size : Int, value : T, *, read_only = false) : Slice(T)
  end
end

struct Slice(T)
  def []?(range : Range) : Slice(T)?
  end
end

struct Slice(T)
  def to_a : Array(T)
  end
end

struct Slice(T)
  def map(*, read_only = false, & : T -> U) : Slice(U) forall U
  end

  def map_with_index(offset = 0, *, read_only = false, & : (T, Int32) -> U) : Slice(U) forall U
  end
end
