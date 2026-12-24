class Compress::Gzip::Writer
  def self.open(io : IO, level = Compress::Gzip::DEFAULT_COMPRESSION, sync_close = false, & : Compress::Gzip::Writer -> U) : U forall U
  end

  def self.open(filename : String, level = Compress::Gzip::DEFAULT_COMPRESSION, & : Compress::Gzip::Writer -> U) : U forall U
  end
end

class Compress::Gzip::Reader
  def self.open(io : IO, sync_close = false, & : Compress::Gzip::Reader -> U) : U forall U
  end

  def self.open(filename : String, & : Compress::Gzip::Reader -> U) : U forall U
  end
end
