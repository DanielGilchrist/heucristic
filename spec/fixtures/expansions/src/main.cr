require "./uses"

macro doubled(value)
  {{ value }} * 2
end

def entry : Int32
  doubled(4)
end

entry
