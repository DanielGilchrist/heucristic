require "../../spec_helper"

private def reference_lines(marked : String) : Array(Int32)
  before, _, after = marked.partition('‸')
  found = Array(Int32).new
  with_document(before + after) do |client|
    line = before.count('\n')
    column = before.size - (before.rindex('\n') || -1) - 1
    client.references(DOCUMENT_URI, line, column).result.try(&.as_a?).try &.each do |place|
      found << place["range"]["start"]["line"].as_i + 1
    end
  end
  found.sort!
end

private APART = "class Apart\n  def go : Nil; end\nend\nApart.new.go\n"

describe Heucristic::Server::References do
  {
    {"a class it inherits from", [9], <<-CR},
      class A
        def ‸go : Nil; end
      end
      class B < A; end
      B.new.go
      CR
    {"a subclass that overrides it", [12], <<-CR},
      class A
        def go : Nil; end
      end
      class B < A
        def ‸go : Nil; end
      end
      def use(a : A) : Nil
        a.go
      end
      CR
    {"a module it includes", [11], <<-CR},
      module M
        def ‸go : Nil; end
      end
      class B
        include M
      end
      B.new.go
      CR
    {"a class that includes the module", [11], <<-CR},
      module M; end
      class B
        include M
        def ‸go : Nil; end
      end
      def use(m : M) : Nil
        m.go
      end
      CR
    {"the parent of a class that includes the module", [13], <<-CR},
      module M; end
      class A
        def ‸go : Nil; end
      end
      class B < A
        include M
      end
      def use(m : M) : Nil
        m.go
      end
      CR
    {"a module its class extends", [11], <<-CR},
      module M
        def ‸go : Nil; end
      end
      class B
        extend M
      end
      B.go
      CR
    {"a module that extends itself", [9], <<-CR},
      module M
        extend self
        def ‸go : Nil; end
      end
      M.go
      CR
    {"one member of a union", [9], <<-CR},
      class A
        def ‸go : Nil; end
      end
      def use(x : A | Apart) : Nil
        x.go
      end
      CR
    {"a module included at the top level", [9], <<-CR},
      module M
        def ‸go : Nil; end
      end
      include M
      go
      CR
    {"a method at the top level", [8, 11], <<-CR},
      def ‸go : Nil; end
      class B
        def use : Nil
          go
        end
      end
      go
      CR
    {"a method of every class", [9], <<-CR},
      class Class
        def ‸go : Nil; end
      end
      class B; end
      B.go
      CR
    {"a class method it inherits", [9], <<-CR},
      class A
        def self.‸go : Nil; end
      end
      class B < A; end
      B.go
      CR
    {"its own class from inside", [8], <<-CR},
      class A
        def ‸go : Nil; end
        def use : Nil
          go
        end
      end
      CR
    {"a module that includes the module", [11], <<-CR},
      module M; end
      module N
        include M
        def ‸go : Nil; end
      end
      def use(m : M) : Nil
        m.go
      end
      CR
    {"a constructor by its own name", [8], <<-CR},
      class A
        def ‸initialize; end
        def reset : Nil
          initialize
        end
      end
      CR
  }.each do |route, lines, source|
    it "finds a call that reaches #{route}" do
      reference_lines(APART + source).should eq(lines)
    end
  end
end
