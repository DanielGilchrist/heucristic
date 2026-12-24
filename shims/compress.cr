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

class Compress::Deflate::Writer
  def self.open(io : IO, level : Int32 = Compress::Deflate::DEFAULT_COMPRESSION, strategy : Compress::Deflate::Strategy = Compress::Deflate::Strategy::DEFAULT, sync_close : Bool = false, dict : Bytes? = nil, & : Compress::Deflate::Writer -> U) : U forall U
  end
end

class Compress::Zlib::Writer
  def self.open(io : IO, level = Zlib::DEFAULT_COMPRESSION, sync_close = false, dict : Bytes? = nil, & : Compress::Zlib::Writer -> U) : U forall U
  end

  def self.open(filename : String, level = Zlib::DEFAULT_COMPRESSION, dict : Bytes? = nil, & : Compress::Zlib::Writer -> U) : U forall U
  end
end

class Compress::Deflate::Reader
  def self.open(io : IO, sync_close : Bool = false, dict : Bytes? = nil, & : Compress::Deflate::Reader -> U) : U forall U
  end
end

class Compress::Zlib::Reader
  def self.open(io : IO, sync_close = false, dict : Bytes? = nil, & : Compress::Zlib::Reader -> U) : U forall U
  end
end

class Compress::Zip::Writer
  def self.open(io : IO, sync_close = false, & : Compress::Zip::Writer -> U) : U forall U
  end

  def self.open(filename : Path | String, & : Compress::Zip::Writer -> U) : U forall U
  end
end

class Compress::Zip::Reader
  def self.open(io : IO, sync_close = false, & : Compress::Zip::Reader -> U) : U forall U
  end

  def self.open(filename : Path | String, & : Compress::Zip::Reader -> U) : U forall U
  end
end

class Compress::Zip::File
  def self.open(io : IO, sync_close = false, & : Compress::Zip::File -> U) : U forall U
  end

  def self.open(filename : Path | String, & : Compress::Zip::File -> U) : U forall U
  end
end
