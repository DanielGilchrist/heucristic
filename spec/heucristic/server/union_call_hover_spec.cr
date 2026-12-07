require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

describe Heucristic::Server::Loop, "hover on a call on a nilable receiver" do
  uri = "file:///tmp/heucristic-spec/union_call.cr"
  source = <<-CR
    class Tree
      def tree? : Bool
        true
      end
    end

    class Grid
      def at?(x : Int32) : Tree?
        nil
      end
    end

    grid = Grid.new
    flags = grid.at?(1).try(&.tree?)
    flags
    CR

  it "describes the call for each member of the receiver" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty", stdlib: true)
    client.await_notification(Notice::Indexed, 60.seconds)
    client.open(uri, source)
    client.await_diagnostics

    text = hover_text(client.hover(uri, 13, 21)).to_s
    text.should contain("# Nil#try")
    text.should contain("```crystal\nBool | Nil\n```")
    text.should_not contain("unknown")
    client.shutdown
  end
end
