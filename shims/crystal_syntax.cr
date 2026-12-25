class Crystal::ASTNode
  def accept(visitor) : Nil
  end

  def at(location : Location?) : self
  end

  def at(node : ASTNode) : self
  end
end

class Crystal::NilableCast
  def to : Crystal::ASTNode
  end
end

class Crystal::Parser
  def parse : Crystal::ASTNode
  end

  def next_token : Crystal::Token
  end
end

class Crystal::Location
  def line_number : Int32
  end

  def column_number : Int32
  end

  def filename : String | Crystal::VirtualFile | Nil
  end
end

class Crystal::ASTNode
  def transform(transformer) : Crystal::ASTNode
  end

  def name_location : Nil
  end
end

class Crystal::Call
  def name_size : Int32
  end
end

class Crystal::Path
  def self.global(names) : Crystal::Path
  end
end

class Crystal::Lexer
  def filename=(filename) : typeof(filename)
  end
end

class Crystal::Parser
  def wants_doc=(@wants_doc : Bool) : Bool
  end
end

class Crystal::NumberLiteral
  def self.new(value : Number) : self
  end
end

class Crystal::Expressions
  def location : Crystal::Location?
  end

  def end_location : Crystal::Location?
  end
end

class Crystal::BinaryOp
  def end_location : Crystal::Location?
  end
end

class Crystal::Transformer
  def transform(node : AsmOperand) : Crystal::AsmOperand
  end
end

class Crystal::UnaryExpression
  def end_location : Crystal::Location?
  end
end

class Crystal::NamedArgument
  def end_location : Crystal::Location?
  end
end

class Crystal::Assign
  def end_location : Crystal::Location?
  end
end

class Crystal::OpAssign
  def end_location : Crystal::Location?
  end
end

class Crystal::MultiAssign
  def end_location : Crystal::Location?
  end
end

class Crystal::VisibilityModifier
  def end_location : Crystal::Location?
  end
end

class Crystal::ControlExpression
  def end_location : Crystal::Location?
  end
end

class Crystal::Yield
  def end_location : Crystal::Location?
  end
end

class Crystal::Include
  def end_location : Crystal::Location?
  end
end

class Crystal::Extend
  def end_location : Crystal::Location?
  end
end

class Crystal::Cast
  def end_location : Crystal::Location?
  end
end

class Crystal::NilableCast
  def end_location : Crystal::Location?
  end
end

class Crystal::Lexer
  def next_token : Crystal::Token
  end

  def next_string_token(delimiter_state) : Crystal::Token
  end
end

class Crystal::Location
  def original_filename : String?
  end
end
