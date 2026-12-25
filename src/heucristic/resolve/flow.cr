require "compiler/crystal/syntax"
require "../syntax/assign_targets"
require "./terminator"
require "./local_assignments"
require "./reassignment"
require "./body_facts"
require "./block_inputs"
require "./case_tests"
require "./escapes"
require "./repeated"

module Heucristic
  module Resolve
    class Flow
      record Truthy, positive : Bool
      record IsA, types : Array(Crystal::ASTNode), positive : Bool
      record RespondsTo, method : String, positive : Bool
      record Assigned, value : Crystal::ASTNode, within : Array(Crystal::ASTNode)
      record Declared,
        restriction : Crystal::ASTNode,
        value : Crystal::ASTNode? = nil,
        within : Array(Crystal::ASTNode) = Array(Crystal::ASTNode).new
      record OrAssigned, value : Crystal::ASTNode, within : Array(Crystal::ASTNode)
      record AndAssigned, value : Crystal::ASTNode, within : Array(Crystal::ASTNode)
      record Reassigned,
        values : Array(Reassignment),
        within : Array(Crystal::ASTNode),
        definite : Bool = false
      record Looped, loop : Repeated, read : LoopRead
      record Branch, positive : Bool, body : Crystal::ASTNode?
      record Branched,
        cond : Crystal::ASTNode,
        branches : Array(Branch),
        within : Array(Crystal::ASTNode),
        assigns : Bool

      enum LoopRead
        Head
        After
      end

      enum Start
        Unbound
        Bound
      end

      class Merged
        getter paths : Array(Array(Step))

        def initialize(@paths : Array(Array(Step))) : Nil
        end

        def assigns? : Bool
          paths.any?(&.any? { |step| Narrowing.assigning?(step) })
        end
      end

      alias Step = Truthy | IsA | RespondsTo | Assigned | OrAssigned | AndAssigned | Reassigned |
                   Branched | Declared | Merged | Looped

      getter steps : Array(Step)

      def self.steps(
        name : String,
        ancestors : Array(Crystal::ASTNode),
        exits : Terminator,
        facts : BodyFacts? = nil,
        from : Int32 = 0,
      ) : Array(Step)
        flow = new(name, exits, facts, from > 0 ? Start::Bound : Start::Unbound)
        (from...ancestors.size - 1).each do |index|
          flow.between(ancestors[index], ancestors[index + 1], ancestors, index + 1)
        end
        flow.steps
      end

      def self.tested_type(cond : Crystal::ASTNode) : Crystal::ASTNode?
        case cond
        in Crystal::Path, Crystal::Generic then cond
        in Crystal::NilLiteral             then Crystal::Path.global(CoreType::Nil.type_name)
        in Crystal::IsA                    then cond.const if cond.obj.is_a?(Crystal::ImplicitObj)
        in Crystal::ASTNode                then nil
        end
      end

      def initialize(
        @name : String,
        @exits : Terminator,
        @facts : BodyFacts? = nil,
        @start : Start = :unbound,
      ) : Nil
        @steps = Array(Step).new
        @base = Array(Crystal::ASTNode).new
        @base_size = 0
        @extra = Array(Crystal::ASTNode).new
      end

      def between(
        parent : Crystal::ASTNode,
        child : Crystal::ASTNode,
        ancestors : Array(Crystal::ASTNode),
        depth : Int32,
      ) : Nil
        enter(ancestors, depth)
        case parent
        in Crystal::If
          condition(parent.cond, true) if parent.then.same?(child)
          condition(parent.cond, false) if parent.else.same?(child)
        in Crystal::Unless
          condition(parent.cond, false) if parent.then.same?(child)
          condition(parent.cond, true) if parent.else.same?(child)
        in Crystal::While
          head(Repeated.of(parent, here))
          condition(parent.cond, true) if parent.body.same?(child)
        in Crystal::Until
          head(Repeated.of(parent, here))
          condition(parent.cond, false) if parent.body.same?(child)
        in Crystal::Block
          if parent.body.same?(child) && !BlockInputs.binds?(parent, @name)
            head(Repeated.of(parent, here))
          end
        in Crystal::And
          condition(parent.left, true) if parent.right.same?(child)
        in Crystal::Or
          condition(parent.left, false) if parent.right.same?(child)
        in Crystal::Case
          case_branch(parent, child)
        in Crystal::Select
          select_branch(parent, child)
        in Crystal::ExceptionHandler
          handler_branch(parent, child)
        in Crystal::Expressions
          sequence(parent, child)
        in Crystal::Call
          operands_before(parent, child)
        in Crystal::When, Crystal::ASTNode
          nil
        end
      end

      def collect(cond : Crystal::ASTNode, positive : Bool, prefix : Array(Crystal::ASTNode)) : Nil
        enter(prefix, prefix.size)
        condition(cond, positive)
      end

      def collect_assigned(cond : Crystal::ASTNode, prefix : Array(Crystal::ASTNode)) : Nil
        enter(prefix, prefix.size)
        assigned(cond)
      end

      def walk(body : Crystal::ASTNode, prefix : Array(Crystal::ASTNode)) : Nil
        enter(prefix, prefix.size)
        statements = body.is_a?(Crystal::Expressions) ? body.expressions : [body]
        statements.each { |statement| guard(statement) }
      end

      def exits?(node : Crystal::ASTNode?) : Bool
        exits?(node, here)
      end

      def exits?(node : Crystal::ASTNode?, path : Array(Crystal::ASTNode)) : Bool
        case node
        in Crystal::Return, Crystal::Break, Crystal::Next then true
        in Crystal::Call
          @exits.terminates?(node, path + [node])
        in Crystal::Expressions
          node.expressions.last?.try { |last| exits?(last, path + [node]) } || false
        in Crystal::If, Crystal::Unless
          exits?(node.then, path + [node]) && exits?(node.else, path + [node])
        in Crystal::Case             then every_branch_exits?(node, path + [node])
        in Crystal::ExceptionHandler then every_rescue_exits?(node, path + [node])
        in Crystal::ASTNode, Nil     then false
        end
      end

      private def every_branch_exits?(node : Crystal::Case, path : Array(Crystal::ASTNode)) : Bool
        otherwise = node.else
        return false unless otherwise ? exits?(otherwise, path) : node.exhaustive?

        node.whens.all? { |branch| exits?(branch.body, path + [branch]) }
      end

      private def every_rescue_exits?(
        node : Crystal::ExceptionHandler,
        path : Array(Crystal::ASTNode),
      ) : Bool
        return false if node.ensure
        return false unless exits?(node.body, path) || exits?(node.else, path)

        rescues = node.rescues || Array(Crystal::Rescue).new
        rescues.all? { |handler| exits?(handler.body, path + [handler]) }
      end

      private def sequence(block : Crystal::Expressions, child : Crystal::ASTNode) : Nil
        statements = block.expressions
        stop = statements.index(&.same?(child)) || statements.size
        facts = @facts
        candidates = facts ? facts.mentioning_in(@name, block) : (0...statements.size).to_a
        declared = @start.bound? || parameter_in_prefix?
        candidates.each do |index|
          break if index >= stop

          statement = statements[index]
          reassignments = reassignments_within(statement)
          captured = reassignments.all?(&.path.any?(Crystal::Block))
          declared ||= !@steps.empty?
          guard(statement) if declared || reassignments.empty? || !captured
          declared ||= reassignments.any?(&.path.none?(Crystal::Block))
        end
      end

      private def settled_or_exits?(body : Crystal::ASTNode?) : Bool
        return false unless body

        exits?(body) || settles?(body)
      end

      private def settles?(body : Crystal::ASTNode) : Bool
        statements = body.is_a?(Crystal::Expressions) ? body.expressions : [body]
        statements.any? do |statement|
          case statement
          in Crystal::Assign
            target = statement.target
            target.is_a?(Crystal::Var) && target.name == @name
          in Crystal::MultiAssign then !Syntax::AssignTargets.value_of(statement, @name).nil?
          in Crystal::ASTNode     then false
          end
        end
      end

      private def walk_within(body : Crystal::ASTNode) : Nil
        statements = body.is_a?(Crystal::Expressions) ? body.expressions : [body]
        inside(body) { statements.each { |statement| guard(statement) } }
      end

      private def guard(statement : Crystal::ASTNode) : Nil
        inside(statement) { guarded(statement) }
      end

      private def guarded(statement : Crystal::ASTNode) : Nil
        case statement
        in Crystal::Assign
          target = statement.target
          unless target.is_a?(Crystal::Var) && target.name == @name
            return guard(statement.value)
          end

          @steps << Assigned.new(statement.value, here)
        in Crystal::UninitializedVar
          var = statement.var
          return unless var.is_a?(Crystal::Var) && var.name == @name

          @steps << Declared.new(statement.declared_type)
        in Crystal::TypeDeclaration
          var = statement.var
          return nested(statement) unless var.is_a?(Crystal::Var) && var.name == @name

          value = reassigned_later? ? nil : statement.value
          @steps << Declared.new(statement.declared_type, value, here)
        in Crystal::OpAssign
          target = statement.target
          return nested(statement) unless target.is_a?(Crystal::Var) && target.name == @name

          @steps << compound(statement)
        in Crystal::MultiAssign
          value = Syntax::AssignTargets.value_of(statement, @name)
          return nested(statement) unless value

          @steps << Assigned.new(value, here)
        in Crystal::If
          branches = [Branch.new(true, statement.then), Branch.new(false, statement.else)]
          @steps << Branched.new(statement.cond, branches, here, assigns?(statement))
        in Crystal::Unless
          branches = [Branch.new(false, statement.then), Branch.new(true, statement.else)]
          @steps << Branched.new(statement.cond, branches, here, assigns?(statement))
        in Crystal::And, Crystal::Or
          either(statement) if exits?(statement.right) || assigns?(statement)
        in Crystal::Case
          case_statement(statement)
        in Crystal::Select
          merged_select(statement) if assigns?(statement)
        in Crystal::ExceptionHandler
          handled(statement)
        in Crystal::While
          repeated(Repeated.of(statement, here), Tested.new(statement.cond, false))
        in Crystal::Until
          repeated(Repeated.of(statement, here), Tested.new(statement.cond, true))
        in Crystal::Call
          evaluated(statement)
        in Crystal::Expressions
          statement.expressions.each { |expression| guard(expression) }
        in Crystal::ClassDef, Crystal::ModuleDef
          walk_within(statement.body)
        in Crystal::ArrayLiteral, Crystal::TupleLiteral
          statement.elements.each { |element| guard(element) }
        in Crystal::Yield
          statement.exps.each { |expression| guard(expression) }
        in Crystal::ASTNode
          nested(statement)
        end
      end

      private def compound(statement : Crystal::OpAssign) : OrAssigned | AndAssigned | Assigned
        case statement.op
        when "||" then OrAssigned.new(statement.value, here)
        when "&&" then AndAssigned.new(statement.value, here)
        else           Assigned.new(statement, here)
        end
      end

      private def either(statement : Crystal::And | Crystal::Or) : Nil
        runs_right = statement.is_a?(Crystal::And)
        paths = Array(Array(Step)).new(2)
        unless exits?(statement.right)
          paths << path(statement.left, runs_right, statement.right)
        end
        paths << path(statement.left, !runs_right)
        @steps << Merged.new(paths)
      end

      private def path(
        cond : Crystal::ASTNode,
        positive : Bool,
        body : Crystal::ASTNode? = nil,
      ) : Array(Step)
        flow = Flow.new(@name, @exits, @facts)
        flow.collect(cond, positive, here)
        flow.walk(body, here(body)) if body
        flow.steps
      end

      private def handled(statement : Crystal::ExceptionHandler) : Nil
        rescues = statement.rescues || Array(Crystal::Rescue).new
        returning = rescues.reject { |handler| exits?(handler.body) }
        otherwise = statement.else
        if returning.empty? && otherwise.nil?
          walk_within(statement.body)
        elsif undeclared? && settles?(statement.body) &&
              rescues.all? { |handler| settled_or_exits?(handler.body) }
          values = reassignments_within(statement)
          @steps << Reassigned.new(values, here, true) unless values.empty?
        else
          nested(statement.body)
          returning.each { |handler| nested(handler) }
          nested(otherwise) if otherwise
        end
        statement.ensure.try { |body| walk_within(body) }
      end

      private def reassigned_later? : Bool
        facts = @facts
        facts.nil? || !facts.assigned(@name).empty?
      end

      private def undeclared? : Bool
        @start.unbound? && @steps.none? { |step| Narrowing.assigning?(step) } &&
          !parameter_in_prefix?
      end

      private def case_statement(statement : Crystal::Case) : Nil
        subject = unwrapped(statement.cond)
        return conditions(statement) unless subject

        guard(subject)
        tests = CaseTests.of(subject, @name)
        otherwise = statement.else
        assigns = statement.whens.any? { |branch| assigns?(branch) } ||
                  (!otherwise.nil? && assigns?(otherwise))
        exits = tests.tested? && statement.whens.any? { |branch| exits?(branch.body) }
        merged_case(statement, tests) if assigns || exits
      end

      private def conditions(statement : Crystal::Case) : Nil
        exits = statement.whens.any? { |branch| exits?(branch.body) }
        return unless exits || assigns?(statement)

        paths = Array(Array(Step)).new(statement.whens.size + 1)
        earlier = Array(Step).new
        statement.whens.each do |branch|
          unless exits?(branch.body)
            taken = earlier + tested(branch, true)
            paths << continued(taken, branch.body, here(branch, branch.body))
          end
          earlier.concat(tested(branch, false))
        end
        otherwise = statement.else
        if otherwise.nil?
          paths << earlier
        elsif !exits?(otherwise)
          paths << continued(earlier, otherwise, here(otherwise))
        end
        @steps << Merged.new(paths)
      end

      private def tested(branch : Crystal::When, positive : Bool) : Array(Step)
        flow = Flow.new(@name, @exits, @facts)
        conds = branch.conds
        if positive && conds.size > 1
          conds.each { |cond| flow.collect_assigned(cond, here(branch)) }
        else
          conds.each { |cond| flow.collect(cond, positive, here(branch)) }
        end
        flow.steps
      end

      private def merged_case(statement : Crystal::Case, tests : CaseTests) : Nil
        paths = Array(Array(Step)).new(statement.whens.size + 1)
        earlier = Array(Step).new
        statement.whens.each do |branch|
          inside(branch) { earlier.concat(assigned_by(branch)) }
          taken = earlier.dup
          taken.concat(tests.taken(branch.conds))
          unless exits?(branch.body)
            paths << continued(taken, branch.body, here(branch, branch.body))
          end
          earlier.concat(tests.passed(branch.conds))
        end
        otherwise = statement.else
        if otherwise
          paths << continued(earlier, otherwise, here(otherwise)) unless exits?(otherwise)
        elsif !statement.exhaustive?
          paths << earlier
        end
        @steps << Merged.new(paths)
      end

      private def merged_select(statement : Crystal::Select) : Nil
        paths = Array(Array(Step)).new(statement.whens.size + 1)
        statement.whens.each do |branch|
          next if exits?(branch.body)

          received = Array(Step).new
          inside(branch) { received.concat(assigned_by(branch)) }
          paths << continued(received, branch.body, here(branch, branch.body))
        end
        statement.else.try do |otherwise|
          paths << continued(Array(Step).new, otherwise, here(otherwise)) unless exits?(otherwise)
        end
        @steps << Merged.new(paths)
      end

      private def assigned_by(branch : Crystal::When) : Array(Step)
        steps = Array(Step).new
        branch.conds.each_with_index do |cond, index|
          values = reassignments_within(cond)
          next if values.empty?

          if index == 0
            steps.concat(continued(Array(Step).new, cond, here(cond)))
          else
            steps << Reassigned.new(values, here(cond))
          end
        end
        steps
      end

      private def continued(
        steps : Array(Step),
        body : Crystal::ASTNode,
        prefix : Array(Crystal::ASTNode),
      ) : Array(Step)
        flow = Flow.new(@name, @exits, @facts)
        flow.walk(body, prefix)
        steps + flow.steps
      end

      private def unwrapped(node : Crystal::ASTNode?) : Crystal::ASTNode?
        return node.expressions[0] if node.is_a?(Crystal::Expressions) && node.expressions.size == 1

        node
      end

      private def assigns?(statement : Crystal::ASTNode) : Bool
        !reassignments_within(statement).empty?
      end

      private def nested(statement : Crystal::ASTNode) : Nil
        values = reassignments_within(statement)
        @steps << Reassigned.new(values, here(statement)) unless values.empty?
      end

      private def reassignments_within(statement : Crystal::ASTNode) : Array(Reassignment)
        facts = @facts
        return LocalAssignments.locate(statement, @name) unless facts

        facts.reassigned_within(@name, statement)
      end

      private def head(loop : Repeated) : Nil
        return unless assigns?(loop.node) && defined_outside?(loop.node)

        @steps << Looped.new(loop, :head)
      end

      private def repeated(loop : Repeated, left : Tested) : Nil
        return @steps << Looped.new(loop, :after) if assigns?(loop.node)

        condition(left.cond, left.positive) unless Escapes.breaks?(loop.body)
      end

      private def defined_outside?(loop : Crystal::ASTNode) : Bool
        facts = @facts
        return false unless facts

        facts.defined_outside?(@name, loop) do
          parameter_in_prefix? || facts.reassigned(@name).any? do |item|
            item.path.none?(&.same?(loop)) && item.path.all? { |node| enclosing_scope?(node) }
          end
        end
      end

      private def parameter?(definition : Crystal::Def) : Bool
        definition.args.any?(&.name.==(@name)) || definition.block_arg.try(&.name) == @name
      end

      private def enclosing_scope?(node : Crystal::ASTNode) : Bool
        !node.is_a?(Crystal::Block) || in_prefix?(node)
      end

      private def parameter_in_prefix? : Bool
        each_in_prefix do |node|
          case node
          in Crystal::Def     then parameter?(node)
          in Crystal::Block   then BlockInputs.binds?(node, @name)
          in Crystal::ASTNode then false
          end
        end
      end

      private def handler_branch(parent : Crystal::ExceptionHandler, child : Crystal::ASTNode) : Nil
        return if parent.body.same?(child)
        return walk_within(parent.body) if parent.else.same?(child)

        nested(parent.body)
        return unless parent.ensure.same?(child)

        parent.rescues.try &.each { |handler| nested(handler) }
        parent.else.try { |otherwise| nested(otherwise) }
      end

      private def case_branch(parent : Crystal::Case, child : Crystal::ASTNode) : Nil
        subject = unwrapped(parent.cond)
        return if parent.cond.same?(child)
        return condition_branch(parent, child) unless subject

        guard(subject)
        parent.whens.each do |branch|
          inside(branch) { @steps.concat(assigned_by(branch)) }
          break if branch.same?(child)
        end
        tests = CaseTests.of(subject, @name)
        parent.whens.each do |branch|
          return @steps.concat(tests.taken(branch.conds)) if branch.same?(child)

          @steps.concat(tests.passed(branch.conds))
        end
      end

      private def condition_branch(parent : Crystal::Case, child : Crystal::ASTNode) : Nil
        parent.whens.each do |branch|
          return @steps.concat(tested(branch, true)) if branch.same?(child)

          @steps.concat(tested(branch, false))
        end
      end

      private def select_branch(parent : Crystal::Select, child : Crystal::ASTNode) : Nil
        branch = parent.whens.find(&.same?(child))
        inside(branch) { @steps.concat(assigned_by(branch)) } if branch
      end

      private def operands_before(call : Crystal::Call, child : Crystal::ASTNode) : Nil
        obj = call.obj
        return if obj.same?(child)

        guard(obj) if obj && assigns?(obj)
        call.args.each do |argument|
          return if argument.same?(child)

          guard(argument) if assigns?(argument)
        end
      end

      private def condition(cond : Crystal::ASTNode, positive : Bool) : Nil
        case cond
        in Crystal::Var
          @steps << Truthy.new(positive) if cond.name == @name
        in Crystal::IsA        then type_tested(cond, cond.obj, IsA.new([cond.const], positive))
        in Crystal::RespondsTo then type_tested(cond, cond.obj, RespondsTo.new(cond.name, positive))
        in Crystal::Not
          inside(cond) { condition(cond.exp, !positive) }
        in Crystal::And
          inside(cond) { both(cond, positive) }
        in Crystal::Or
          inside(cond) { any(cond, positive) }
        in Crystal::Assign
          target = cond.target
          unless target.is_a?(Crystal::Var) && target.name == @name
            return inside(cond) { condition(cond.value, positive) }
          end

          @steps << Assigned.new(cond.value, here(cond))
          @steps << Truthy.new(positive)
        in Crystal::Expressions
          return unless cond.expressions.size == 1

          inside(cond) { condition(cond.expressions[0], positive) }
        in Crystal::Call
          evaluated(cond)
        in Crystal::ASTNode
          nested(cond)
        end
      end

      private def type_tested(
        cond : Crystal::IsA | Crystal::RespondsTo,
        tested : Crystal::ASTNode,
        test : IsA | RespondsTo,
      ) : Nil
        obj = unwrapped(tested)
        if obj.is_a?(Crystal::Var)
          @steps << test if obj.name == @name
          return
        end
        target = obj.target if obj.is_a?(Crystal::Assign)
        unless obj.is_a?(Crystal::Assign) && target.is_a?(Crystal::Var) && target.name == @name
          return unless obj && assigns?(obj)

          return inside(cond) { guard(obj) }
        end

        @steps << Assigned.new(obj.value, here(cond))
        @steps << test
      end

      private def both(cond : Crystal::And, positive : Bool) : Nil
        if assigns?(cond.right)
          either(cond)
          return unless positive

          filtered(cond.left, true)
          filtered(cond.right, true)
        elsif positive
          condition(cond.left, true)
          condition(cond.right, true)
        else
          assigned(cond.left)
        end
      end

      private def any(cond : Crystal::Or, positive : Bool) : Nil
        if assigns?(cond.right)
          either(cond)
          return if positive

          filtered(cond.left, false)
          filtered(cond.right, false)
        elsif positive
          assigned(cond.left)
          either_is_a(cond)
        else
          condition(cond.left, false)
          condition(cond.right, false)
        end
      end

      private def filtered(cond : Crystal::ASTNode, positive : Bool) : Nil
        @steps.concat(path(cond, positive).reject { |step| Narrowing.assigning?(step) })
      end

      private def assigned(cond : Crystal::ASTNode) : Nil
        return unless assigns?(cond)

        @steps.concat(path(cond, true).select { |step| Narrowing.assigning?(step) })
      end

      private def evaluated(call : Crystal::Call) : Nil
        call.obj.try { |obj| guard(obj) if assigns?(obj) }
        call.args.each { |argument| guard(argument) if assigns?(argument) }
        call.named_args.try &.each { |argument| guard(argument.value) if assigns?(argument.value) }
        block = call.block
        return unless block && reassignments_within(call).any?(&.path.first?.same?(block))

        @steps << Looped.new(Repeated.of(block, here(block)), :after)
      end

      private def inside(node : Crystal::ASTNode, & : ->) : Nil
        @extra << node
        yield
        @extra.pop
      end

      private def enter(base : Array(Crystal::ASTNode), size : Int32) : Nil
        @base = base
        @base_size = size
        @extra.clear
      end

      private def here : Array(Crystal::ASTNode)
        path = Array(Crystal::ASTNode).new(@base_size + @extra.size)
        @base_size.times { |index| path << @base[index] }
        path.concat(@extra)
      end

      private def here(node : Crystal::ASTNode) : Array(Crystal::ASTNode)
        here << node
      end

      private def here(
        first : Crystal::ASTNode,
        second : Crystal::ASTNode,
      ) : Array(Crystal::ASTNode)
        here(first) << second
      end

      private def either_is_a(cond : Crystal::Or) : Nil
        left = Flow.new(@name, @exits)
        right = Flow.new(@name, @exits)
        prefix = here
        left.collect(cond.left, true, prefix)
        right.collect(cond.right, true, prefix)
        first = left.steps.last?
        second = right.steps[0]?
        return unless left.steps.count { |step| !Narrowing.assigning?(step) } == 1
        return unless right.steps.size == 1
        return unless first.is_a?(IsA) && second.is_a?(IsA) && first.positive && second.positive

        @steps << IsA.new(first.types + second.types, true)
      end

      private def in_prefix?(node : Crystal::ASTNode) : Bool
        each_in_prefix(&.same?(node))
      end

      private def each_in_prefix(& : Crystal::ASTNode -> Bool) : Bool
        @base_size.times { |index| return true if yield @base[index] }
        @extra.each { |node| return true if yield node }
        false
      end
    end
  end
end
