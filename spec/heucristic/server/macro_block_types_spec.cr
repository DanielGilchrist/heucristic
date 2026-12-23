require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

private def labels(client : LspClient, uri : String, line : Int32, column : Int32) : Array(String)
  items = client.completion(uri, line, column).result.try(&.["items"].as_a)
  raise "no completion items" unless items
  items.map(&.["label"].as_s)
end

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

  {
    {"wraps its block", wrapping, Array(String).new, %w[InnerAlias InnerLimit InnerType]},
    {
      "splices its block", splicing,
      %w[InnerAlias InnerLimit InnerType], %w[InnerAlias InnerLimit InnerType],
    },
  }.each do |situation, definition, outside, inside|
    it "completes names from the block of a macro that #{situation} where they exist" do
      client = LspClient.in_process
      client.initialize!("/tmp/heucristic-spec-empty")
      client.await_notification(Notice::Indexed)
      client.open(macro_uri, definition)
      client.await_diagnostics
      client.open(uri, <<-CR)
        module Outer
          wrapping(Middle) do
            class InnerType
            end

            alias InnerAlias = String
            InnerLimit = 5

            def self.probe : Nil
              Inner
            end
          end

          def self.other : Nil
            Inner
          end
        end

        Outer::Inner

        module Outer
          wrapping(Middle) do
            def self.written : Nil
              Outer::Inner
            end
          end

          another do
            def self.nearby : Nil
              Inner
            end
          end
        end
        CR
      client.await_diagnostics

      labels(client, uri, 23, 18).sort.should eq(outside)
      labels(client, uri, 29, 11).sort.should eq(outside)
      labels(client, uri, 9, 11).sort.should eq(inside)
      labels(client, uri, 14, 9).sort.should eq(outside)
      labels(client, uri, 18, 12).sort.should eq(outside)
      client.shutdown
    end
  end

  it "still describes a constant and an alias declared in the block" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty")
    client.await_notification(Notice::Indexed)
    client.open(macro_uri, wrapping)
    client.await_diagnostics
    client.open(uri, <<-CR)
      wrapping(Middle) do
        LIMIT = 5
        alias Text = String

        def self.probe(text : Text) : Nil
          LIMIT
        end
      end
      CR
    client.await_diagnostics

    hover_text(client.hover(uri, 5, 5)).to_s.should contain("LIMIT = 5")
    hover_text(client.hover(uri, 4, 25)).to_s.should contain("alias Text = String")
    client.shutdown
  end
end
