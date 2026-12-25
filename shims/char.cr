struct Char
  def <=>(other : Char) : Int32
  end

  def ===(byte : Int) : Bool
  end

  def printable? : Bool
  end

  def step(*, to limit = nil, exclusive : Bool = false) : Iterator(Char)
  end

  def step(*, to limit = nil, exclusive : Bool = false, & : Char ->) : Nil
  end

  def upcase(options : Unicode::CaseOptions = :none, & : Char -> U) : U? forall U
  end

  def downcase(options : Unicode::CaseOptions = :none, & : Char -> U) : U? forall U
  end

  def titlecase(options : Unicode::CaseOptions = :none, & : Char -> U) : U? forall U
  end
end
