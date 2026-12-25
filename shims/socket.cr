class Socket
  def keepalive=(val : Bool) : Bool
  end
end

class IPSocket
  def close : Nil
  end
end

class TCPSocket
  def tcp_keepalive_idle=(val : Int) : typeof(val)
  end

  def tcp_keepalive_interval=(val : Int) : typeof(val)
  end

  def tcp_keepalive_count=(val : Int) : typeof(val)
  end
end

struct Socket::IPAddress
  def self.new(address : String, port : Int32) : self
  end
end

class Socket
  def tty? : Bool
  end
end

class TCPSocket
  def tcp_nodelay=(val : Bool) : Bool
  end
end

class UNIXSocket
  def self.open(path : Path | String, type : Type = Type::STREAM, & : UNIXSocket -> U) : U forall U
  end
end

class Socket < IO
  def fd : Socket::Handle
  end

  def close_read : Nil
  end
end

class TCPSocket
  def self.open(host : String, port, & : TCPSocket -> U) : U forall U
  end
end

class UNIXSocket
  def self.pair(type : Type = Type::STREAM, & : UNIXSocket, UNIXSocket -> U) : U forall U
  end
end
