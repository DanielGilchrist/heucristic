require "compiler/requires"

module EntryProgram
  def self.parse(program : Crystal::Program, path : String) : Crystal::ASTNode
    program.requires.add(path)
    parser = Crystal::Parser.new(File.read(path))
    parser.filename = path
    prelude = Crystal::Require.new("prelude").at(Crystal::Location.new(path, 1, 1))
    Crystal::Expressions.new([prelude, parser.parse] of Crystal::ASTNode)
  end
end
