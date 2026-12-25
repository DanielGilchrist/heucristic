class PrettyPrint
  def self.format(obj, io : IO, width : Int32, newline = "\n", indent = 0) : typeof(io)
  end

  def self.format(io : IO, width : Int32, newline = "\n", indent = 0, & : PrettyPrint ->) : typeof(io)
  end
end
