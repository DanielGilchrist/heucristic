module HTTP::FormData
  def self.parse(io, boundary, &) : Nil
  end

  def self.parse(request : HTTP::Request, &) : Nil
  end
end

module HTTP::FormData
  def self.build(io, boundary = MIME::Multipart.generate_boundary, & : HTTP::FormData::Builder ->) : Nil
  end

  def self.build(response : HTTP::Server::Response, boundary = MIME::Multipart.generate_boundary, & : HTTP::FormData::Builder ->) : String
  end
end
