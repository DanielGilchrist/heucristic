require "compiler/crystal/syntax"
require "../document/span"
require "../syntax/type_reader"
require "../syntax/well_known"
require "./origin"
require "./identity"
require "./shared_record"
require "./variable_mention"

module Heucristic
  module Index
    shared_record InstanceVar,
      name : String,
      owner : Identity,
      type : Syntax::TypeReader::Outcome,
      path : String,
      name_span : Document::Span,
      origin : Origin,
      expression : Crystal::ASTNode? = nil,
      initialized : Bool = false,
      assigned_in : AssignedIn = AtTypeLevel.new do
      record AtTypeLevel
      record InInitialize
      record InMethod
      record ReadsMethod, definition : Crystal::Def

      alias AssignedIn = AtTypeLevel | InInitialize | InMethod | ReadsMethod

      def self.build(
        name : String,
        owner : Identity,
        type : Syntax::TypeReader::Outcome,
        path : String,
        name_span : Document::Span,
        origin : Origin,
        expression : Crystal::ASTNode?,
        initialized : Bool,
        definition : Crystal::Def?,
      ) : InstanceVar
        initialized ||= origin.assigned? && definition.nil?
        new(
          name, owner, type, path, name_span, origin, expression, initialized,
          assigned_in(definition, expression),
        )
      end

      def self.assigned_in(definition : Crystal::Def?, expression : Crystal::ASTNode?) : AssignedIn
        return AtTypeLevel.new unless definition
        return ReadsMethod.new(definition) if expression && VariableMention.in?(expression)

        Syntax::WellKnown::Initialize.named?(definition.name) ? InInitialize.new : InMethod.new
      end

      def in_def? : Bool
        !assigned_in.is_a?(AtTypeLevel)
      end

      def class_var? : Bool
        name.starts_with?("@@")
      end

      def never_nil? : Bool
        place = assigned_in
        case place
        in AtTypeLevel  then initialized
        in InInitialize then !class_var?
        in InMethod     then false
        in ReadsMethod
          !class_var? && Syntax::WellKnown::Initialize.named?(place.definition.name)
        end
      end
    end
  end
end
