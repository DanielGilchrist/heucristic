require "./lsp_client"
require "./hover"

def renamed(marked : String, name : String) : String
  before = marked[0, marked.index!('‸')]
  source = marked.sub('‸', "")
  line = before.count('\n')
  character = before.size - (before.rindex('\n') || -1) - 1
  result = source
  with_document(source) do |client|
    response = client.rename(DOCUMENT_URI, line, character, name)
    if (failure = response.error)
      result = failure["message"].as_s
    elsif (edits = response.result.try(&.as_h?))
      result = applied(source, edits["changes"].as_h.first_value.as_a)
    end
  end
  result
end

def applied(source : String, edits : Array(JSON::Any)) : String
  lines = source.lines
  edits.reverse_each do |edit|
    range = edit["range"]
    row = range["start"]["line"].as_i
    line = lines[row]
    lines[row] = line[0, range["start"]["character"].as_i] + edit["newText"].as_s +
                 line[range["end"]["character"].as_i..]
  end
  lines.join('\n')
end
