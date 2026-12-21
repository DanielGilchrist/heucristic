class HTTP::CompressHandler::CompressIO
  def read(slice : Bytes) : NoReturn
  end

  def close : Nil
  end

  def flush : IO?
  end
end

class HTTP::Server
  def listen(port : Int32, reuse_port : Bool = false) : Nil
  end

  def listen(host : String, port : Int32, reuse_port : Bool = false) : Nil
  end
end
