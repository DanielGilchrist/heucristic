require "compiler/requires"
require "./output"

module CompilerTypes
  class Calls < Crystal::Visitor
    record Site, path : String, line : Int32, column : Int32, name : String

    def initialize(@source : String) : Nil
      @types = Hash(Site, Set(String)).new
      @pending = Array(Crystal::Def).new
      @seen = Set(Crystal::Def).new.compare_by_identity
    end

    def walk(node : Crystal::ASTNode) : Nil
      node.accept(self)
      while (definition = @pending.pop?)
        definition.body.accept(self)
      end
    end

    def found : Array(Call)
      @types.map do |site, types|
        Call.new(site.path, site.line, site.column, site.name, types.to_a.sort!)
      end
    end

    def visit(node : Crystal::Call) : Bool
      store(node)
      node.target_defs.try &.each do |definition|
        @pending << definition if @seen.add?(definition)
      end
      follow(node)
    end

    def visit(node : Crystal::Def) : Bool
      false
    end

    def visit(node : Crystal::ProcLiteral) : Bool
      node.def.body.accept(self)
      false
    end

    def visit(node : Crystal::ASTNode) : Bool
      follow(node)
    end

    private def follow(node : Crystal::ASTNode) : Bool
      replacement = node.expanded if node.responds_to?(:expanded)
      replacement ||= node.syntax_replacement if node.responds_to?(:syntax_replacement)
      return true unless replacement

      replacement.accept(self)
      false
    end

    private def store(node : Crystal::Call) : Nil
      type = node.type?
      location = node.name_location
      return unless type && location
      path = location.filename
      return unless path.is_a?(String) && path.starts_with?(@source)

      site = Site.new(path, location.line_number, location.column_number, node.name)
      (@types[site] ||= Set(String).new) << type.to_s
    end
  end
end
