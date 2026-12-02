require "../../spec_helper"

private alias Notice = Heucristic::Server::Notice

describe Heucristic::Server::Loop, "hover on an assignment target" do
  uri = "file:///tmp/heucristic-spec/assignment_target.cr"
  source = <<-CR
    def part(input : String)
      program = input.chars.reverse!
      next_waypoint = program.pop
      loop do
        break if next_waypoint.nil?
        next_waypoint = program.pop?
      end
    end
    CR

  it "shows the type the target is assigned, not the value it held before" do
    client = LspClient.in_process
    client.initialize!("/tmp/heucristic-spec-empty", stdlib: true)
    client.await_notification(Notice::Indexed, 60.seconds)
    client.open(uri, source)
    client.await_diagnostics

    hover_text(client.hover(uri, 5, 4)).to_s.should contain("Char | Nil")
    hover_text(client.hover(uri, 2, 2)).to_s.should contain("Char")
    hover_text(client.hover(uri, 4, 15)).to_s.should contain("Char | Nil")
    client.shutdown
  end
end
