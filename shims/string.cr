class String
  def split(limit : Int32? = nil, &block : String -> U) : U? forall U
  end

  def split(separator : Char, limit = nil, *, remove_empty = false, &block : String -> U) : U? forall U
  end

  def split(separator : String, limit = nil, *, remove_empty = false, &block : String -> U) : U? forall U
  end

  def rindex(search : Char, offset = size - 1) : Int32?
  end

  def self.build(capacity = 64, & : String::Builder ->) : self
  end

  def to_i(base : Int = 10, whitespace : Bool = true, underscore : Bool = false, prefix : Bool = false, strict : Bool = true, leading_zero_is_octal : Bool = false) : Int32
  end

  def each_byte(& : UInt8 ->) : Nil
  end

  def each_byte : Iterator(UInt8)
  end

  def to_i?(base : Int = 10, whitespace : Bool = true, underscore : Bool = false, prefix : Bool = false, strict : Bool = true, leading_zero_is_octal : Bool = false) : Int32?
  end
end

class String
  def index(search : String, offset = 0) : Int32?
  end

  def each_line(chomp = true, *, remove_empty : Bool = false) : Iterator(String)
  end

  def each_char : Iterator(Char)
  end

  def each_char_with_index(offset = 0, & : Char, Int32 ->) : Nil
  end

  def self.new(slice : Bytes, *, truncate_at_null : Bool = false) : String
  end

  def self.new(chars : UInt8*) : String
  end

  def self.new(chars : UInt8*, bytesize, size = 0) : String
  end

  def self.new(capacity : Int, &) : String
  end
end

class String
  def char_index_to_byte_index(index) : Int32 | typeof(index) | Nil
  end

  def char_at(index : Int, & : -> U) : Char | U forall U
  end

  def []?(str : String | Char) : typeof(str) | Nil
  end
end
