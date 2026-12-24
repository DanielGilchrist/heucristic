require "../../spec_helper"

describe Heucristic::Resolve::Compiled do
  compiled = Heucristic::Resolve::Compiled.new(
    {
      Heucristic::Index::MacroTarget::Loose => Set{"/p/hook.cr", "/p/a.cr"},
      Heucristic::Index::MacroTarget::Main  => Set{"/p/a.cr", "/p/b.cr"},
    },
    Array(String).new
  )

  {
    "/p/hook.cr" => true,
    "/p/a.cr"    => false,
    "/p/b.cr"    => false,
    "/p/none.cr" => false,
  }.each do |path, loose|
    it "answers #{loose} when asked if only a loose file loads #{path}" do
      compiled.only_loose?(path).should eq(loose)
    end
  end
end
