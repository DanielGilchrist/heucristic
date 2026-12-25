require "./receivers"

record SizedAs, body : String, types : Array(String)

def size_receivers(prelude : String, body : String) : Array(String)
  sized_below(prelude, "\ndef subject(n : Int32, q : Int32?) : Nil\n  #{body}\nend\n")
end

def top_level_receivers(prelude : String, body : String) : Array(String)
  sized_below(prelude, "\n#{body}\n")
end

private def sized_below(prelude : String, below : String) : Array(String)
  source = prelude + below
  first = prelude.lines.size
  types = Array(String).new
  source.each_line.with_index do |line, index|
    next if index < first

    line.scan(/\w\.(size)\b/) do |match|
      found = receiver_at(source, index + 1, match.begin(1) + 1)
      types << found.split(/ \| (?![^(]*\))/).sort!.join(" | ")
    end
  end
  types
end
