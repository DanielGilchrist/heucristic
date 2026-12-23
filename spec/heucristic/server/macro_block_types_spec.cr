require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

describe Heucristic::Server::Loop, "types declared inside a macro's block" do
  macro_uri = "file:///tmp/heucristic-spec-empty/wrapping.cr"
  uri = "file:///tmp/heucristic-spec-empty/wrapped.cr"
  source = <<-CR
    module Outer
      wrapping(Middle) do
        class Inner
        end

        def self.probe(inner : Inner) : Nil
          inner
        end
      end
    end
    CR
  wrapping = "macro wrapping(name)\n  class {{ name.id }}\n    {{ yield }}\n  end\nend\n"
  splicing = "macro wrapping(name)\n  {{ yield }}\nend\n"

  it "says the type is unknown and still jumps to its declaration" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty")
    client.await_notification(Notice::Indexed)
    client.open(macro_uri, wrapping)
    client.await_diagnostics
    client.open(uri, source)
    published = client.await_diagnostics.params.try(&.["diagnostics"].as_a)
    published.should eq(Array(JSON::Any).new)

    hover_text(client.hover(uri, 6, 7)).to_s.should contain("puts inside another type")
    named = hover_text(client.hover(uri, 5, 28)).to_s
    named.should contain("puts inside another type")
    named.should_not contain("Outer::Inner")
    definition = client.definition(uri, 5, 28).result.try(&.as_a?)
    definition.try(&.map(&.["range"]["start"]["line"].as_i)).should eq([2])
    client.shutdown
  end

  it "types it again once the macro stops wrapping its block" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty")
    client.await_notification(Notice::Indexed)
    client.open(macro_uri, wrapping)
    client.await_diagnostics
    client.open(uri, source)
    client.await_diagnostics
    hover_text(client.hover(uri, 6, 7)).to_s.should contain("puts inside another type")

    client.change(macro_uri, 2, [{"text" => splicing}])
    client.await_diagnostics
    hover_text(client.hover(uri, 6, 7)).to_s.should contain("Outer::Inner")
    client.shutdown
  end
end
