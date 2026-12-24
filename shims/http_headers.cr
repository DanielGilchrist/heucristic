struct HTTP::Headers
  def each(& : {String, Array(String)} ->) : Nil
  end
end

class HTTP::Cookies
  def each(& : HTTP::Cookie ->) : Nil
  end
end
