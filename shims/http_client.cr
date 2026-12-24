class HTTP::Client
  def self.new(uri : URI, tls : TLSContext = nil, & : HTTP::Client -> U) : U forall U
  end

  def self.new(host : String, port = nil, tls : TLSContext = nil, & : HTTP::Client -> U) : U forall U
  end
end

class HTTP::Client
  def exec(request : HTTP::Request, &block : HTTP::Client::Response -> U) : U forall U
  end

  def exec(method : String, path, headers : HTTP::Headers? = nil, body : BodyType = nil, & : HTTP::Client::Response -> U) : U forall U
  end

  def self.exec(method, url : String | URI, headers : HTTP::Headers? = nil, body : BodyType = nil, tls : TLSContext = nil, & : HTTP::Client::Response -> U) : U forall U
  end
end
