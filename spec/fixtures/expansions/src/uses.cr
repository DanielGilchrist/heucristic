def packed : Int32
  Bytes[1_u8, 2_u8].size
end

packed

macro halting(code)
  puts {{ code }}
  next
end

def register(&block : Int32 -> Nil) : Nil
  block.call(1)
end

class Routes
  register do |number|
    halting(number) if number > 1
  end
end

macro answering(message)
  {% if message.includes?("/") %}
    if packed > 1
      halting(1)
    else
      raise {{ message }}
    end
  {% else %}
    puts {{ message }}
  {% end %}
end

class Answers
  register do |number|
    answering("a/b") if number > 1
    answering("plain") if number > 2
  end
end

def answered : Nil
  while packed > 1
    answering("a/b")
  end
end

answered

macro tripled(value)
  {{ value }} * 3
end

macro noting(name)
  def {{ name.id }} : Int32
    1
  end
end

tripled(packed).abs

class Notes
  noting "first"
end

Notes.new.first
