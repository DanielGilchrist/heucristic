require "compiler/crystal/syntax"
require "./owner"

module Heucristic
  module Index
    class GeneratedPrivacy
      def initialize(@private_lines : Hash(Int32, String)) : Nil
      end

      def modifier(node : Crystal::VisibilityModifier, enclosing : Owner) : Nil
      end

      def release : Nil
      end

      def private_path(node : Crystal::ASTNode) : String?
        node.location.try { |location| @private_lines[location.line_number]? }
      end

      def identity(
        full : String,
        name : Crystal::Path,
        enclosing : Owner,
        declaration : Crystal::ASTNode?,
      ) : Identity
        path = private_path(name)
        return FilePrivate.new(full, path) if path

        case enclosing
        in FilePrivate      then FilePrivate.new(full, enclosing.path)
        in Public, TopLevel then Public.new(full)
        end
      end
    end
  end
end
