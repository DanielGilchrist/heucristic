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
