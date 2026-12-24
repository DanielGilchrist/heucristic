class Exception
  def initialize(@message : String? = nil, @cause : Exception? = nil) : typeof(cause)
  end

  def backtrace? : Array(String)?
  end
end

class Crystal::Loader::LoadError
  def message : String
  end
end
