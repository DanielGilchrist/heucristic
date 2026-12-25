module ENV
  def self.[]=(key : String, value : String?) : typeof(value)
  end
end

module ENV
  def self.each(& : {String, String} ->) : Nil
  end
end
