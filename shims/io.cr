class IO
  def flush : Nil
  end

  def read_bytes(type : T.class, format : IO::ByteFormat = IO::ByteFormat::SystemEndian) : T forall T
  end
end

class IO
  def read(slice : Bytes) : Int32
  end

  def close : Nil
  end
end

module IO::Buffered
  def buffer_size=(value) : typeof(value)
  end
end

abstract class IO
  def rewind : self
  end
end

class IO
  def each_line(*args, **options) : Iterator(String)
  end

  def each_char : Iterator(Char)
  end

  def each_byte : Iterator(UInt8)
  end
end

class IO::Memory
  def seek(offset, whence : Seek = Seek::Set) : typeof(offset)
  end

  def read_at(offset, bytesize, & : IO -> U) : U forall U
  end
end
