require "../document/span"
require "./arity"
require "./def_origin"
require "./owner"
require "./parameter"
require "./signature"
require "./receiver"
require "./visibility"
require "./instance_var_read"
require "./shared_record"

module Heucristic
  module Index
    shared_record Def,
      name : String,
      owner : Owner,
      receiver : Receiver,
      path : String,
      name_span : Document::Span,
      arity : Arity,
      parameters : Array(Parameter),
      return_type : Restriction,
      free_vars : Array(String),
      yields : Bool,
      forwards_to : Crystal::ASTNode? = nil,
      node : Crystal::Def? = nil,
      with_yield : Bool = false,
      macro_body : Bool = false,
      abstract_def : Bool = false,
      visibility : Visibility = Visibility::Public,
      private_path : String? = nil,
      exit_call : String? = nil,
      constructs : Bool = false,
      captures_block : Bool = false,
      reads : InstanceVarRead? = nil,
      origin : DefOrigin = DefOrigin::Written do
      def self.synthetic(
        name : String,
        owner : Owner,
        path : String,
        name_span : Document::Span,
        origin : DefOrigin,
        receiver : Receiver = Receiver::Instance,
        parameters : Array(Parameter) = Array(Parameter).new,
        return_type : Restriction = Unrestricted.new,
        arity : Arity = Arity.new(parameters.size, 0, false),
        visibility : Visibility = Visibility::Public,
        reads : InstanceVarRead? = nil,
      ) : Def
        new(
          name: name,
          owner: owner,
          receiver: receiver,
          path: path,
          name_span: name_span,
          arity: arity,
          parameters: parameters,
          return_type: return_type,
          free_vars: Array(String).new,
          yields: false,
          visibility: visibility,
          reads: reads,
          origin: origin,
        )
      end

      def self.forwarder(
        name : String,
        owner : Owner,
        path : String,
        name_span : Document::Span,
        target : Crystal::ASTNode,
      ) : Def
        splat = Parameter.new("args", "args", Unrestricted.new, nil, :splat)
        options = Parameter.new("options", "options", Unrestricted.new, nil, :double_splat)
        new(
          name: name,
          owner: owner,
          receiver: Receiver::Instance,
          path: path,
          name_span: name_span,
          arity: Arity.anything,
          parameters: [splat, options],
          return_type: Unrestricted.new,
          free_vars: Array(String).new,
          yields: false,
          forwards_to: target,
          origin: :forwarded,
        )
      end

      def assigns_argument? : Bool
        origin.accessor? && name.ends_with?('=')
      end

      def callable?(with_block : Bool) : Bool
        !forwards_to.nil? || yields == with_block
      end

      def visible_from?(path : String?) : Bool
        path.nil? || private_path.nil? || private_path == path
      end

      def takes_self? : Bool
        parameters.any? do |parameter|
          restriction = parameter.restriction
          restriction.is_a?(Syntax::Type) && Syntax::SelfType.within?(restriction)
        end
      end

      def qualified : String
        namespace = owner
        case namespace
        in TopLevel then name
        in Identity then "#{namespace}#{receiver.metaclass? ? "." : "#"}#{name}"
        end
      end

      def signature : String
        Signature.render(receiver.metaclass? ? "self" : nil, name, parameters, return_type)
      end

      def identity : String
        "#{qualified}(#{parameters.map(&.identity).join(", ")})"
      end

      def same_identity?(other : Def) : Bool
        name == other.name && owner == other.owner && receiver == other.receiver &&
          parameters.size == other.parameters.size &&
          (0...parameters.size).all? do |index|
            parameters[index].same_identity?(other.parameters[index])
          end
      end

      def positional : Array(Parameter)
        only_positional? ? parameters : parameters.select(&.kind.positional?)
      end

      def replaces?(earlier : Def) : Bool
        return false unless earlier.path == path && earlier.name_span.before?(name_span)
        return true if same_identity?(earlier)
        return false unless name == earlier.name && owner == earlier.owner
        return false unless receiver == earlier.receiver && yields == earlier.yields
        return false unless parameters.size >= earlier.parameters.size
        return false unless only_positional? && earlier.only_positional?

        (0...parameters.size).all? do |index|
          parameter = parameters[index]
          matching = earlier.parameters[index]?
          matching ? parameter.restriction == matching.restriction : !parameter.default.nil?
        end
      end

      def unrestricted_identity : String
        "#{qualified}(#{parameters.map(&.unrestricted_identity).join(", ")})"
      end

      protected def only_positional? : Bool
        parameters.all?(&.kind.positional?)
      end
    end
  end
end
