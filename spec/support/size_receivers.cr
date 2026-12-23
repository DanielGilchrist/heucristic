require "./receivers"

record SizedAs, body : String, types : Array(String)

def size_receivers(prelude : String, body : String) : Array(String)
  before = prelude.lines.size + 2
  source = "#{prelude}\ndef subject(n : Int32, q : Int32?) : Nil\n  #{body}\nend\n"
  line = source.lines[before - 1]
  types = Array(String).new
  line.scan(/\w\.(size)\b/) do |match|
    types << receiver_at(source, before, match.begin(1) + 1).split(" | ").sort!.join(" | ")
  end
  types
end
