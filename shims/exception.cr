class Exception
  def backtrace? : Array(String)?
  end
end

class Crystal::Loader::LoadError
  def message : String
  end
end
