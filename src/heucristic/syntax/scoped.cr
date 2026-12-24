require "compiler/crystal/syntax"
require "./target"
require "./defined_variables"
require "../syntax"
require "../index/macro_text"
require "../crystal_version"
require "../index/synthesized"
require "../index/record_head"
require "../index/file_privacy"

module Heucristic
  module Syntax
    class Scoped < Crystal::Visitor
      @enclosing : Array(Index::Identity)
      @type_vars : Array(String)
      @defs : Array(Crystal::Def)
      @blocks : Array(Crystal::Call)

      def initialize(@path : String?, @version : CrystalVersion::Detected) : Nil
        @privacy = Index::FilePrivacy.new(@path)
        @enclosing = Array(Index::Identity).new
        @type_vars = Array(String).new
        @defs = Array(Crystal::Def).new
        @blocks = Array(Crystal::Call).new
        @nodes = Array(Crystal::ASTNode).new
      end

      def initialize(
        enclosing : Array(Index::Identity),
        type_vars : Array(String),
        definition : Crystal::Def,
        @path : String?,
        @version : CrystalVersion::Detected,
      ) : Nil
        @privacy = Index::FilePrivacy.new(@path)
        @enclosing = enclosing.dup
        @type_vars = type_vars.dup
        @defs = [definition]
        @blocks = Array(Crystal::Call).new
        @nodes = Array(Crystal::ASTNode).new
      end

      def visit_any(node : Crystal::ASTNode) : Bool
        @nodes << node
        true
      end

      def end_visit_any(node : Crystal::ASTNode) : Nil
        @nodes.pop
      end

      def visit(node : Crystal::VisibilityModifier) : Bool
        @privacy.modifier(node, owner)
        true
      end

      def end_visit(node : Crystal::VisibilityModifier) : Nil
        @privacy.release
      end

      def visit(node : Crystal::Def) : Bool
        @defs << node
        receiver = node.receiver
        @enclosing += [identity_of(receiver, nil)] if receiver.is_a?(Crystal::Path)
        node.free_vars.try { |vars| @type_vars += vars }
        true
      end

      def end_visit(node : Crystal::Def) : Nil
        @defs.pop
        @enclosing = @enclosing[0, @enclosing.size - 1] if node.receiver.is_a?(Crystal::Path)
        node.free_vars.try { |vars| drop_type_vars(vars.size) }
      end

      def visit(node : Crystal::Call) : Bool
        @blocks += [node] if node.block
        if (head = Index::RecordHead.of(node))
          @enclosing += [identity_of(head.name, node)]
          @type_vars += head.type_vars
        end
        true
      end

      def end_visit(node : Crystal::Call) : Nil
        @blocks = @blocks[0, @blocks.size - 1] if node.block
        return unless (head = Index::RecordHead.of(node))

        @enclosing = @enclosing[0, @enclosing.size - 1]
        drop_type_vars(head.type_vars.size)
      end

      def visit(
        node : Crystal::ClassDef | Crystal::ModuleDef | Crystal::EnumDef | Crystal::LibDef,
      ) : Bool
        @enclosing += [identity_of(node.name, node)]
        type_vars_of(node).try { |vars| @type_vars += vars }
        true
      end

      def visit(node : Crystal::Macro | Crystal::MacroFor | Crystal::MacroExpression) : Bool
        false
      end

      def visit(node : Crystal::MacroIf) : Bool
        expanded = expansion_of(node)
        return false if expanded.is_a?(Index::MacroText::Undecidable)

        definition = @defs.last?
        root = @nodes.first?
        variables = if definition
                      DefinedVariables.of(definition)
                    elsif root
                      DefinedVariables.at_top_level(root)
                    else
                      Set(String).new
                    end
        place = FragmentPlace.of(definition)
        fragment = Syntax.parse_fragment(expanded.text, "", expanded.at, place, variables)
        fragment.accept(self) unless fragment.is_a?(Syntax::Broken)
        false
      end

      def visit(node : Crystal::ASTNode) : Bool
        true
      end

      def end_visit(
        node : Crystal::ClassDef | Crystal::ModuleDef | Crystal::EnumDef | Crystal::LibDef,
      ) : Nil
        @enclosing = @enclosing[0, @enclosing.size - 1]
        type_vars_of(node).try { |vars| drop_type_vars(vars.size) }
      end

      protected def expansion_of(
        node : Crystal::MacroIf,
      ) : Index::MacroText::Expansion | Index::MacroText::Undecidable
        Index::MacroText.expand(node, @version)
      end

      protected def context : Context
        Context.new(@enclosing, @type_vars, @defs.last?, @blocks, @nodes.dup, @path)
      end

      private def drop_type_vars(count : Int32) : Nil
        return if count.zero?

        @type_vars = @type_vars[0, @type_vars.size - count]
      end

      private def type_vars_of(node : Crystal::ASTNode) : Array(String)?
        case node
        in Crystal::ClassDef, Crystal::ModuleDef then node.type_vars
        in Crystal::ASTNode                      then nil
        end
      end

      private def owner : Index::Owner
        @enclosing.last? || Index::TopLevel.new
      end

      private def identity_of(
        name : Crystal::Path,
        declaration : Crystal::ASTNode?,
      ) : Index::Identity
        @privacy.identity(qualify(name), name, owner, declaration)
      end

      private def qualify(name : Crystal::Path) : String
        own = name.names.size == 1 ? name.names.first : name.names.join("::")
        return own if name.global? || @enclosing.empty?

        "#{@enclosing.last}::#{own}"
      end
    end
  end
end
