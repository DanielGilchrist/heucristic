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
