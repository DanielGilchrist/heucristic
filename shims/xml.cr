class XML::Node
  def xpath(path, namespaces = nil, variables = nil) : Bool | Float64 | String | XML::NodeSet
  end

  def xpath_bool(path, namespaces = nil, variables = nil) : Bool
  end

  def xpath_float(path, namespaces = nil, variables = nil) : Float64
  end

  def xpath_nodes(path, namespaces = nil, variables = nil) : XML::NodeSet
  end

  def xpath_node(path, namespaces = nil, variables = nil) : XML::Node?
  end

  def xpath_string(path, namespaces = nil, variables = nil) : String
  end
end

class XML::Builder
  def element(__name__ : String, **attributes, & : -> U) : U forall U
  end

  def element(__name__ : String, attributes : Hash | NamedTuple, & : -> U) : U forall U
  end

  def element(__name__ : String, **attributes) : Nil
  end

  def element(__prefix__ : String?, __name__ : String, __namespace_uri__ : String?, **attributes, & : -> U) : U forall U
  end

  def element(__prefix__ : String?, __name__ : String, __namespace_uri__ : String?, attributes : Hash | NamedTuple, & : -> U) : U forall U
  end

  def attributes(**attributes) : Nil
  end
end

module XML
  def self.build(version : String? = nil, encoding : String? = nil, indent = nil, quote_char = nil, & : XML::Builder ->) : String
  end

  def self.build_fragment(*, indent = nil, quote_char = nil, & : XML::Builder ->) : String
  end
end

class XML::Node
  def ==(other : Node) : Bool
  end
end
