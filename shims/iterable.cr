module Iterable(T)
  def each_slice(count : Int, reuse = false) : Iterator(Array(T))
  end

  def each_with_index(offset = 0) : Iterator(Tuple(T, typeof(offset)))
  end
end

module Iterable(T)
  def cycle : Iterator(T)
  end

  def cycle(n) : Iterator(T)
  end
end

module Iterable(T)
  def each_cons(count : Int, reuse = false) : Iterator(Array(T))
  end

  def each_with_object(obj) : Iterator(Tuple(T, typeof(obj)))
  end

  def slice_after(reuse : Bool | Array(T) = false, &block : T -> B) : Iterator(Array(T)) forall B
  end

  def slice_after(pattern, reuse : Bool | Array(T) = false) : Iterator(Array(T))
  end

  def slice_before(reuse : Bool | Array(T) = false, &block : T -> B) : Iterator(Array(T)) forall B
  end

  def slice_before(pattern, reuse : Bool | Array(T) = false) : Iterator(Array(T))
  end

  def slice_when(reuse : Bool | Array(T) = false, &block : T, T -> B) : Iterator(Array(T)) forall B
  end

  def chunk_while(reuse : Bool | Array(T) = false, &block : T, T -> B) : Iterator(Array(T)) forall B
  end
end
