struct UUID
  def self.new(slice : Slice(UInt8), variant : Variant? = nil, version : Version? = nil) : self
  end

  def self.new(uuid : UUID, variant : Variant? = nil, version : Version? = nil) : self
  end

  def self.new(value : String, variant : Variant? = nil, version : Version? = nil) : self
  end

  def self.v7(random r : Random = Random::Secure) : self
  end
end
