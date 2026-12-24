class OptionParser
  def on(flag : String, description : String, &block : String ->) : OptionParser::Handler
  end

  def on(short_flag : String, long_flag : String, description : String, &block : String ->) : OptionParser::Handler
  end

  def invalid_option(&@invalid_option : String ->) : Proc(String, Nil)
  end
end

class OptionParser
  def self.new(*, gnu_optional_args : Bool = false, & : OptionParser ->) : self
  end

  def unknown_args(&@unknown_args : Array(String), Array(String) ->) : Proc(Array(String), Array(String), Nil)
  end

  def missing_option(&@missing_option : String ->) : Proc(String, Nil)
  end
end
