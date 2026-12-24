require "../../spec_helper"

private PATHS = <<-CR
  class String
  end
  struct Int32
  end
  struct Char
  end
  class Paths
    def self.join(a : String, b : String) : String
    end
    def self.join(a : String, b : Int32) : Char
    end
    def self.echo(a : T) : T forall T
    end
  end
  CR

private def receiver_for(source : String) : Heucristic::Resolve::Receiver
  tree = Heucristic::Syntax.parse(source, "a.cr")
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  workspace = Heucristic::Index::Workspace.new
  text = Heucristic::Document::Text.new(source)
  workspace.update(Heucristic::Index::Collector.collect("a.cr", text, tree, SPEC_CRYSTAL))
  types = Heucristic::Resolve::Types.new(workspace)
  Heucristic::Resolve::Receiver.new(
    workspace, Heucristic::Index::Shims.new, types,
    Heucristic::Resolve::Methods.new(workspace, types)
  )
end

private def variable(
  receiver : Heucristic::Resolve::Receiver,
  name : String,
  owner : String = "Chain",
) : Heucristic::Resolve::Resolution
  enclosing = [Heucristic::Index::Public.new(owner)] of Heucristic::Index::Identity
  context = Heucristic::Syntax::Context.new(enclosing, Array(String).new, nil, "a.cr")
  receiver.instance_var(name, context)
end

private def assigning(assignments : Enumerable(String)) : Heucristic::Resolve::Receiver
  receiver_for("#{PATHS}\nclass Chain\n  def initialize\n#{assignments.join('\n')}\n  end\nend\n")
end

private def chain(size : Int32) : Heucristic::Resolve::Receiver
  links = (0...size).map { |index| "@v#{index} = Paths.join(@v#{index + 1}, @v#{index + 1})" }
  assigning(links + ["@v#{size} = \"a\""])
end

private def ring(size : Int32) : Heucristic::Resolve::Receiver
  assigning((0...size).map do |index|
    "@v#{index} = Paths.join(@v#{(index + 1) % size}, @v#{(index + 1) % size})"
  end)
end

private OWNER = Heucristic::Index::Public.new("Chain")

private class Asked
  getter names = Array(String).new

  def initialize(@reads : Hash(String, Array(String))) : Nil
    @open = Heucristic::Resolve::OpenVariables.new
  end

  def ask(
    name : String,
    visiting : Array(Heucristic::Resolve::Visit) = Array(Heucristic::Resolve::Visit).new,
  ) : Heucristic::Resolve::Resolution
    visit = Heucristic::Resolve::InstanceVarVisit.new(OWNER, name)
    key = Heucristic::Resolve::OpenVariables::Key.new(
      visit, Heucristic::Resolve::Scope.of(OWNER)
    )
    @open.type(key, visiting) do |inner|
      @names << name
      @reads.fetch(name, Array(String).new).each { |read| ask(read, inner) }
      Heucristic::Resolve::TypeRef.of(:nil)
    end
  end
end

private def order(reads : Hash(String, Array(String))) : String
  asked = Asked.new(reads)
  asked.ask("a")
  asked.names.join
end

describe Heucristic::Resolve::OpenVariables do
  {
    {"a variable read twice", {"a" => ["b", "b"]}, "ab"},
    {"one that stopped at an open variable", {"a" => ["b", "b"], "b" => ["a"]}, "abb"},
    {"one whose reads stopped at an open variable",
     {"a" => ["b", "b"], "b" => ["c"], "c" => ["a"]}, "abcbc"},
    {"one that stopped before a complete read",
     {"a" => ["b", "b"], "b" => ["a", "c"]}, "abcb"},
    {"one that stopped only at itself", {"a" => ["b", "b"], "b" => ["b"]}, "ab"},
  }.each do |label, reads, expected|
    it "types #{label} in the order #{expected}" do
      order(reads).should eq(expected)
    end
  end

  it "forgets every variable once the outermost one is typed" do
    asked = Asked.new({"a" => ["b"]})
    asked.ask("a")
    asked.ask("b")
    asked.names.should eq(["a", "b", "b"])
  end

  it "gives up past its limit, and starts again for the next query" do
    limit = Heucristic::Resolve::OpenVariables::LIMIT
    asked = Asked.new({"a" => (0...limit * 2).map(&.to_s)})
    2.times { asked.ask("a") }
    asked.names.size.should eq(limit * 2)
  end

  it "follows the variables and includers being typed, not the methods" do
    variable = Heucristic::Resolve::InstanceVarVisit.new(OWNER, "@a")
    includer = Heucristic::Resolve::IncluderVisit.new(OWNER)
    constant = Heucristic::Resolve::ConstantVisit.new(OWNER)
    visiting = [variable, constant, includer] of Heucristic::Resolve::Visit
    Heucristic::Resolve::OpenVariables.kept(visiting).should eq([variable, includer])
  end

  it "keeps apart the same variable of two applications of a generic" do
    receiver = receiver_for(<<-CR)
      #{PATHS}
      class Box(T)
        def initialize(value : T)
          @value = value
        end
        def value
          @value
        end
      end
      class Chain
        def initialize
          @value = Paths.echo({Box(Char).new('c').value, Box(String).new("a").value})
        end
      end
      CR
    variable(receiver, "@value").to_s.should eq("Tuple(Char, String)")
  end

  it "types each variable of a chain once, however many times the next one is read" do
    short = chain(10)
    long = chain(20)
    variable(long, "@v0").to_s.should eq("String")

    allocations { variable(long, "@v0") }.should be < allocations { variable(short, "@v0") } * 4
  end

  it "gives up on variables that all depend on each other" do
    receiver = ring(40)
    variable(receiver, "@v0").should be_a(Heucristic::Resolve::Unknown)
    allocations { variable(receiver, "@v0") }.should be < 200_000
  end

  it "types a variable assigned from itself by what else it is assigned" do
    receiver = assigning(["@path = \"a\"", "@path = Paths.join(@path, \"b\")"])
    variable(receiver, "@path").to_s.should eq("String")
  end

  it "types a variable the same whether or not another one was asked for first" do
    links = ["@a = [@b, 1]", "@b = {@c, @c}", "@c = 'c'", "@d = [@b]"]
    asked = assigning(links)
    variable(asked, "@a")
    fresh = assigning(links)
    {"@b", "@c", "@d"}.each do |name|
      variable(asked, name).to_s.should eq(variable(fresh, name).to_s)
    end
  end

  it "keeps apart the variables of one name in two types" do
    receiver = receiver_for(<<-CR)
      #{PATHS}
      class Other
        getter value
        def initialize
          @value = 'c'
        end
      end
      class Chain
        def initialize
          @value = Paths.echo(Other.new.value)
        end
      end
      CR
    variable(receiver, "@value").to_s.should eq("Char")
  end
end

private def reading_module_variable(fillers : Int32) : Heucristic::Resolve::Receiver
  others = (0...fillers).map do |index|
    "module Other#{index}\nend\nclass Uses#{index}\n  include Other#{index}\nend\n"
  end
  receiver_for(<<-CR)
    #{PATHS}
    #{others.join}
    module Named
      def label
        @label
      end
    end
    class Holder
      include Named
      def initialize
        @label = "a"
      end
    end
    CR
end

describe "Heucristic::Resolve::InstanceVarTypes allocation" do
  it "allocates no more for a module's variable when other types include other modules" do
    owner = "Named"
    small = reading_module_variable(5)
    large = reading_module_variable(50)
    {small, large}.each do |receiver|
      variable(receiver, "@label", owner).to_s.should eq("String")
      receiver.invalidate
    end
    assert_constant_allocation(small, large) do |receiver|
      variable(receiver, "@label", owner)
    end
  end
end
