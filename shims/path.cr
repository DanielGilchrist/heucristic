struct Path
  def ==(other : self) : Bool
  end
end

struct Path
  def <=>(other : Path) : Int32
  end

  def each_part(& : String ->) : Nil
  end
end
