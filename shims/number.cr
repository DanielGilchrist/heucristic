struct Number
  def round(digits : Number, base = 10, *, mode : RoundingMode = :ties_even) : self
  end
end

struct Number
  def //(other) : self
  end

  def abs2 : self
  end

  def significant(digits, base = 10) : self
  end
end
