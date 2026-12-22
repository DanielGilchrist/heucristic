require "../../src/heucristic/resolve/receiver"
require "../../src/heucristic/index/def"

module Score
  record Outcome,
    path : String,
    line : Int32,
    column : Int32,
    call : Crystal::Call,
    result : Heucristic::Resolve::Resolution,
    targets : Array(Heucristic::Index::Def),
    interpolated : Bool do
    def name : String
      call.name
    end

    def location : String
      "#{path}:#{line}:#{column}"
    end
  end
end
