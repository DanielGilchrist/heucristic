class YAML::PullParser
  def read_stream(& : -> U) : U forall U
  end

  def read_document(& : -> U) : U forall U
  end

  def read_sequence(& : -> U) : U forall U
  end

  def read_mapping(& : -> U) : U forall U
  end
end

class YAML::Builder
  def scalar(value, anchor : String? = nil, tag : String? = nil, style : YAML::ScalarStyle = YAML::ScalarStyle::ANY) : Nil
  end
end

struct YAML::Any
  def ==(other : YAML::Any) : Bool
  end

  def ==(other) : Bool
  end
end

struct Value
  def ==(other : YAML::Any) : Bool
  end
end

struct Struct
  def ==(other : YAML::Any) : Bool
  end
end

class Reference
  def ==(other : YAML::Any) : Bool
  end
end

class Array(T)
  def ==(other : YAML::Any) : Bool
  end
end

class Hash(K, V)
  def ==(other : YAML::Any) : Bool
  end
end

module YAML
  def self.build(& : YAML::Builder ->) : String
  end

  def self.build(io : IO, & : YAML::Builder ->) : Nil
  end
end
