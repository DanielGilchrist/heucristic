struct URI::Params
  def []=(name, value : String | Array(String)) : Array(String)
  end

  def to_s(*, space_to_plus : Bool = true) : String
  end
end

class URI::Params::Builder
  def add(key, value : String?) : self
  end

  def add(key, values : Array) : self
  end
end

struct URI::Params
  def fetch(name, default : U) : String | U forall U
  end

  def fetch(name, & : typeof(name) -> U) : String | U forall U
  end

  def each(& : {String, String} ->) : Nil
  end
end

class URI
  def host=(host : String?) : typeof(host)
  end

  def query_params=(params : URI::Params) : String
  end
end

struct URI::Params
  def add(name, value) : Array(String)
  end
end
