module JSON
  def self.build(indent : String | Int | Nil = nil, & : JSON::Builder ->) : String
  end

  def self.build(io : IO, indent : String | Int | Nil = nil, & : JSON::Builder ->) : Nil
  end
end

class JSON::Builder
  def object(& : -> U) : U forall U
  end

  def field(name, & : -> U) : U forall U
  end
end

class JSON::Builder::Escape
  def read(slice : Bytes) : NoReturn
  end
end

class JSON::Builder
  def array(& : -> U) : U forall U
  end
end

struct JSON::Any
  def ==(other : JSON::Any) : Bool
  end

  def ==(other) : Bool
  end
end

class JSON::PullParser
  def read_object(& : String ->) : JSON::PullParser::Kind
  end

  def read_array(&) : JSON::PullParser::Kind
  end
end

class JSON::Builder
  def document(& : -> U) : U forall U
  end
end

struct Value
  def ==(other : JSON::Any) : Bool
  end
end

class Reference
  def ==(other : JSON::Any) : Bool
  end
end

class Array(T)
  def ==(other : JSON::Any) : Bool
  end
end

class Hash(K, V)
  def ==(other : JSON::Any) : Bool
  end
end
