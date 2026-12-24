class Log::Metadata
  def each(& : {Symbol, Value} ->) : Nil
  end
end

class Log::Metadata
  def ==(other) : Bool
  end
end

class String
  def ==(other : Log::Metadata::Value) : Bool
  end
end

struct Value
  def ==(other : Log::Metadata::Value) : Bool
  end
end
