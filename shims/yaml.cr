class YAML::PullParser
  def read_stream(& : -> U) : U forall U
  end

  def read_document(& : -> U) : U forall U
  end

  def read_sequence(& : -> U) : U forall U
  end

  def read_mapping(& : -> U) : U forall U
  end
end

class YAML::Builder
  def scalar(value, anchor : String? = nil, tag : String? = nil, style : YAML::ScalarStyle = YAML::ScalarStyle::ANY) : Nil
  end
end
