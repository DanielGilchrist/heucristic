require "./main"

private class Hidden
  Template.setup(Hidden)
end

Hidden::Query.new.found
