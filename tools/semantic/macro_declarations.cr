require "compiler/requires"

module Semantic
  class MacroDeclarations < Crystal::Visitor
    record Key, owner : UInt64, name : String

    def initialize(program : Crystal::Program) : Nil
      @files = Hash(Key, Crystal::VirtualFile).new
      @including = Set(UInt64).new
      @scopes = [program] of Crystal::Type
    end

    def file(owner : Crystal::Type, name : String) : Crystal::VirtualFile?
      @files[Key.new(owner.object_id, name)]?
    end

    def includes_into?(type : Crystal::Type) : Bool
      @including.includes?(type.object_id)
    end

    def visit(node : Crystal::Require) : Bool
      node.expanded.try(&.accept(self))
      false
    end

    def visit(node : Crystal::ClassDef | Crystal::ModuleDef) : Bool
      type = node.resolved_type?
      return false unless type

      @scopes << type
      expand_hooks(node)
      node.body.accept(self)
      @scopes.pop
      false
    end

    def visit(node : Crystal::Include) : Bool
      created = node.location.try(&.filename).is_a?(Crystal::VirtualFile)
      @including << @scopes.last.object_id if created
      expand_hooks(node)
      false
    end

    def visit(node : Crystal::Extend) : Bool
      expand_hooks(node)
      false
    end

    def visit(
      node : Crystal::Call | Crystal::MacroExpression | Crystal::MacroIf | Crystal::MacroFor,
    ) : Bool
      node.expanded.try(&.accept(self))
      false
    end

    def visit(node : Crystal::Assign) : Bool
      store(node.target)
      false
    end

    def visit(node : Crystal::TypeDeclaration | Crystal::UninitializedVar) : Bool
      store(node.var)
      false
    end

    def visit(node : Crystal::Expressions | Crystal::FileNode | Crystal::VisibilityModifier) : Bool
      true
    end

    def visit(node : Crystal::ASTNode) : Bool
      false
    end

    private def expand_hooks(node : Crystal::ASTNode) : Nil
      return unless node.is_a?(Crystal::HookExpansionsContainer)

      node.hook_expansions.try(&.each(&.accept(self)))
    end

    private def store(target : Crystal::ASTNode) : Nil
      return unless target.is_a?(Crystal::InstanceVar) || target.is_a?(Crystal::ClassVar)
      file = target.location.try(&.filename)
      return unless file.is_a?(Crystal::VirtualFile)

      @files[Key.new(@scopes.last.object_id, target.name)] ||= file
    end
  end
end
