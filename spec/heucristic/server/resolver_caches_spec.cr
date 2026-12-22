require "../../spec_helper"

private MAIN = "file:///tmp/heucristic-spec/caches_main.cr"
private DEFS = "file:///tmp/heucristic-spec/caches_defs.cr"

private def hovers_after(before : String, after : String, main : String) : {String, String}
  client = LspClient.in_process
  client.initialize!("/tmp/heucristic-spec-empty")
  client.await_notification(Heucristic::Server::Notice::Indexed)
  client.open(DEFS, before)
  client.open(MAIN, main)
  client.await_diagnostics
  first = hover_text(client.hover(MAIN, 0, 0)).to_s
  client.change(DEFS, 2, [{"text" => after}])
  second = hover_text(client.hover(MAIN, 0, 0)).to_s
  client.shutdown
  {first, second}
end

describe Heucristic::Server::ResolverCaches do
  it "follows an alias to its new target after an edit" do
    source = "class A; end\nclass B; end\ndef make : Made; end\n"
    first, second = hovers_after(
      "#{source}alias Made = A | Nil\n", "#{source}alias Made = B | Nil\n", "x = make\n"
    )
    first.should contain("A | Nil")
    second.should contain("B | Nil")
  end

  it "searches a new superclass after an edit" do
    source = "class A\n  def go : Int32; end\nend\nclass B\n  def go : String; end\nend\n"
    first, second = hovers_after(
      "#{source}class C < A; end\n", "#{source}class C < B; end\n", "x = C.new.go\n"
    )
    first.should contain("Int32")
    second.should contain("String")
  end
end
