module Math
  def min(value1 : T, value2 : U) : T | U forall T, U
  end

  def max(value1 : T, value2 : U) : T | U forall T, U
  end
end

module Math
  def pw2ceil(v : Int::Primitive) : typeof(v)
  end
end
