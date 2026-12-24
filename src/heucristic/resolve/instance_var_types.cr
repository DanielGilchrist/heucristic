require "compiler/crystal/syntax"
require "../index/def"
require "../index/evident"
require "../index/instance_var"
require "../index/workspace"
require "../syntax/argument_dependence"
require "../syntax/type_reader"
require "./binding"
require "./builtins"
require "./resolution"
require "./scope"
require "./typer"
require "./not_declared"
require "./open_variables"
require "./types"
require "./unions"
require "./visit"

module Heucristic
  module Resolve
    class InstanceVarTypes
      record Guess, entry : Index::InstanceVar, level : Index::Identity, scope : Scope

      def initialize(
        @workspace : Index::Workspace,
        @types : Types,
        @unions : Unions,
        @typer : Typer,
      ) : Nil
        @open = OpenVariables.new
      end

      def of(name : String, context : Syntax::Context, visiting : Array(Visit)) : Resolution
        owner = context.owner
        if owner.is_a?(Index::TopLevel)
          return Unknown.new(:no_annotation, "#{name} outside any type")
        end

        of(name, owner, visiting)
      end

      def declared(name : String, context : Syntax::Context) : Resolution | NotDeclared
        owner = context.owner
        return NotDeclared.new if owner.is_a?(Index::TopLevel)

        levels_of(owner).each do |level|
          builtin = Builtins.instance_var(level, name)
          return @types.resolve(builtin, own_scope(level)) if builtin.is_a?(Syntax::Type)

          entries = entries_at(level, name).select(&.origin.declared?)
          next if entries.empty?

          scope = level == owner ? own_scope(owner) : inherited_scope(owner, level)
          return scope if scope.is_a?(Unknown)

          return declared_union(entries, scope)
        end
        NotDeclared.new
      end

      def read(
        entry : Index::Def,
        name : String,
        visiting : Array(Visit),
        & : -> _
      ) : Resolution
        owner = entry.owner
        if owner.is_a?(Index::TopLevel)
          return Unknown.new(:no_annotation, "#{name} outside any type")
        end
        visit = DefVisit.of(entry)
        return visit.cycle if visiting.includes?(visit)

        inner = visiting + [visit]
        return of(name, owner, inner) if entries_at(owner, name).empty?

        scope = yield
        scope.is_a?(Unknown) ? scope : of(name, owner, inner, scope)
      end

      private def of(
        name : String,
        owner : Index::Identity,
        visiting : Array(Visit),
        within : Scope = own_scope(owner),
      ) : Resolution
        guesses = Array(Guess).new
        levels_of(owner).each do |level|
          builtin = Builtins.instance_var(level, name)
          if builtin.is_a?(Syntax::Type)
            return @types.resolve(builtin, level == owner ? within : own_scope(level))
          end

          entries = entries_at(level, name)
          next if entries.empty?

          scope = level == owner ? within : inherited_scope(owner, level)
          return scope if scope.is_a?(Unknown)

          declared = entries.select(&.origin.declared?)
          return declared_union(declared, scope) unless declared.empty?

          entries.each { |entry| guesses << Guess.new(entry, level, scope) }
        end

        from_includers = includers(name, owner, visiting)
        return from_includers if from_includers
        unless guesses.empty?
          key = OpenVariables::Key.new(InstanceVarVisit.new(owner, name), within)
          return @open.type(key, OpenVariables.kept(visiting)) { |inner| guessed(guesses, inner) }
        end

        Unknown.new(
          :no_annotation, "#{name} is never declared or assigned an evident type in #{owner}"
        )
      end

      private def guessed(guesses : Array(Guess), visiting : Array(Visit)) : Resolution
        by_parameter = guesses.any?(&.entry.origin.parameter?)
        ignored = Array(Unknown).new
        typed = Array(Resolution).new(guesses.size + 1)
        guesses.each do |guess|
          resolution = assigned(guess.entry, guess.level, guess.scope, visiting)
          if resolution.is_a?(Unknown)
            return resolution unless by_parameter || guess.entry.expression.is_a?(Crystal::Var)

            ignored << resolution
          else
            typed << resolution
          end
        end
        return ignored[0] if typed.empty?

        typed << TypeRef.of(:nil) if guesses.none?(&.entry.never_nil?)
        @unions.union(typed)
      end

      private def assigned(
        entry : Index::InstanceVar,
        level : Index::Identity,
        scope : Scope,
        visiting : Array(Visit),
      ) : Resolution
        type = entry.type
        expression = entry.expression
        if type.is_a?(Syntax::Type)
          evident = @types.resolve(type, scope.at(entry.path))
          return evident unless expression && @types.unapplied_generic?(evident)

          applied = guess(expression, entry, level, visiting)
          return applied.is_a?(Unknown) ? evident : applied
        end
        expression = source_of(entry, expression) if expression
        return inference_needed(entry) unless expression && guessable?(expression)
        return inference_needed(entry) if free_parameter?(entry, expression)

        guessed = guess(expression, entry, level, visiting)
        guessed.is_a?(Unknown) ? inference_needed(entry) : guessed
      end

      private def guess(
        expression : Crystal::ASTNode,
        entry : Index::InstanceVar,
        level : Index::Identity,
        visiting : Array(Visit),
      ) : Resolution
        context = Syntax::Context.new(
          [level], @types.type_vars_of(level), signature_of(entry), entry.path
        )
        @typer.type_of(expression, Frame.new(context, Array(Binding).new, visiting))
      end

      private def source_of(
        entry : Index::InstanceVar,
        expression : Crystal::ASTNode,
      ) : Crystal::ASTNode
        signature = signature_of(entry)
        return expression unless signature
        parameter = parameter_of(expression, signature)
        return expression unless parameter
        default = parameter.default_value
        return expression unless default

        restriction = parameter.restriction
        restriction.nil? || free?(restriction, signature) ? default : expression
      end

      private def free_parameter?(
        entry : Index::InstanceVar,
        expression : Crystal::ASTNode,
      ) : Bool
        signature = signature_of(entry)
        return false unless signature

        leaves(expression).any? do |leaf|
          restriction = parameter_of(leaf, signature).try(&.restriction)
          !restriction.nil? && free?(restriction, signature)
        end
      end

      private def parameter_of(
        expression : Crystal::ASTNode,
        signature : Crystal::Def,
      ) : Crystal::Arg?
        return unless expression.is_a?(Crystal::Var)

        signature.args.find(&.name.==(expression.name))
      end

      private def free?(restriction : Crystal::ASTNode, signature : Crystal::Def) : Bool
        free_vars = signature.free_vars
        return false unless free_vars

        type = Syntax::TypeReader.read(restriction)
        type.is_a?(Syntax::Type) && Syntax::ArgumentDependence.within?(type, free_vars)
      end

      private def signature_of(entry : Index::InstanceVar) : Crystal::Def?
        place = entry.assigned_in
        case place
        in Index::ReadsMethod                                       then place.signature
        in Index::AtTypeLevel, Index::InInitialize, Index::InMethod then nil
        end
      end

      private def inference_needed(entry : Index::InstanceVar) : Unknown
        line = entry.name_span.start_line + 1
        value = entry.expression.try(&.to_s) || "a value heucristic cannot read"
        Unknown.new(
          :inference_needed,
          "#{entry.name} is assigned #{value} at #{File.basename(entry.path)}:#{line}, " \
          "which heucristic cannot type. Declare it with `#{entry.name} : Type`",
          Unknown::UndeclaredInstanceVar.new(entry),
        )
      end

      private def levels_of(owner : Index::Identity) : Array(Index::Identity)
        levels = [owner]
        chain = @types.ancestors(owner)
        levels.concat(chain) unless chain.is_a?(Unknown)
        levels
      end

      private def entries_at(level : Index::Identity, name : String) : Array(Index::InstanceVar)
        @workspace.instance_vars_of(level).select(&.name.==(name))
      end

      private def declared_union(entries : Array(Index::InstanceVar), scope : Scope) : Resolution
        typed = Array(Resolution).new(entries.size)
        entries.each { |entry| typed << @types.resolve(entry.type, scope.at(entry.path)) }
        @unions.union(typed)
      end

      private def guessable?(expression : Crystal::ASTNode) : Bool
        leaves(expression).all? do |leaf|
          next true if Index::Evident.type(leaf).is_a?(Syntax::Type)

          case leaf
          in Crystal::Var, Crystal::Path then true
          in Crystal::Call               then leaf.obj.is_a?(Crystal::Path)
          in Crystal::ASTNode            then false
          end
        end
      end

      private def leaves(node : Crystal::ASTNode) : Array(Crystal::ASTNode)
        case node
        in Crystal::ArrayLiteral, Crystal::TupleLiteral
          node.elements.flat_map { |element| leaves(element) }
        in Crystal::HashLiteral
          node.entries.flat_map { |entry| leaves(entry.key) + leaves(entry.value) }
        in Crystal::NamedTupleLiteral
          node.entries.flat_map { |entry| leaves(entry.value) }
        in Crystal::RangeLiteral
          leaves(node.from) + leaves(node.to)
        in Crystal::ASTNode
          [node] of Crystal::ASTNode
        end
      end

      private def includers(
        name : String,
        owner : Index::Identity,
        visiting : Array(Visit),
      ) : Resolution?
        return unless @workspace.module?(owner)
        visit = IncluderVisit.new(owner)
        return if @open.cut?(visit, OpenVariables.kept(visiting))

        found = Array(Resolution).new
        @workspace.each_mixin do |mixin|
          next unless mixin.kind.include?
          target = mixin.target
          next unless target.is_a?(Syntax::Type)
          includer = mixin.owner
          next unless includer.is_a?(Index::Identity)

          resolved = @types.resolve_lexically(target, Scope.of(includer, mixin.path))
          next unless resolved.is_a?(TypeRef) && resolved.identity == owner

          context = Syntax::Context.new([includer], Array(String).new, nil)
          resolution = of(name, context, visiting + [visit])
          found << resolution unless resolution.is_a?(Unknown)
        end
        return if found.empty?

        @unions.union(found)
      end

      private def own_scope(owner : Index::Identity) : Scope
        Scope.new(owner, @types.type_vars_of(owner))
      end

      private def inherited_scope(
        owner : Index::Identity,
        level : Index::Identity,
      ) : Scope | Unknown
        this = TypeRef.new(owner, Array(Resolution).new)
        bindings = @types.bindings(this, level)
        return bindings if bindings.is_a?(Unknown)

        Scope.new(level, @types.type_vars_of(level), bindings)
      end
    end
  end
end
