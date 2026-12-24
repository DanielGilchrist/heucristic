require "../../spec_helper"
require "../../support/size_receivers"

private PRELUDE = <<-CR
  struct Nil
  end

  struct Int32
    def >(other : Int32) : Bool
    end
  end

  struct Bool
  end

  def stop : NoReturn
  end
  CR

describe Heucristic::Resolve::Flow, "a branch that leaves on every path" do
  {
    "if q.nil?; if n > 1; return; else; return; end; end; q.size"                 => "Int32",
    "if q.nil?; if n > 1; return; end; end; q.size"                               => "Int32 | Nil",
    "if q.nil?; if n > 1; 1; else; return; end; end; q.size"                      => "Int32 | Nil",
    "if q.nil?; unless n > 1; return; else; stop; end; end; q.size"               => "Int32",
    "if q.nil?; n > 1 ? return : stop; end; q.size"                               => "Int32",
    "if q.nil?; case n; when 1; return; else; return; end; end; q.size"           => "Int32",
    "if q.nil?; case n; when 1; return; else; 1; end; end; q.size"                => "Int32 | Nil",
    "if q.nil?; case n; when 1; 1; else; return; end; end; q.size"                => "Int32 | Nil",
    "if q.nil?; case n; when 1; return; end; end; q.size"                         => "Int32 | Nil",
    "if q.nil?; case n > 1; in true; return; in false; return; end; end; q.size"  => "Int32",
    "if q.nil?; case n > 1; in true; return; in false; 1; end; end; q.size"       => "Int32 | Nil",
    "if q.nil?; begin; return; rescue; return; end; end; q.size"                  => "Int32",
    "if q.nil?; begin; return; rescue; 1; end; end; q.size"                       => "Int32 | Nil",
    "if q.nil?; begin; return; rescue KeyError; rescue; return; end; end; q.size" => "Int32 | Nil",
    "if q.nil?; begin; n > 1; rescue; return; end; end; q.size"                   => "Int32 | Nil",
    "if q.nil?; begin; n > 1; rescue; return; else; return; end; end; q.size"     => "Int32",
    "if q.nil?; begin; return; ensure; n > 1; end; end; q.size"                   => "Int32 | Nil",
    "begin; d = 1; rescue; if n > 1; return; else; return; end; end; d.size"      => "Int32",
    "begin; d = 1; rescue; if n > 1; return; end; end; d.size"                    => "Int32 | Nil",
  }.each do |body, type|
    it "types `#{body}` (crystal build: #{type})" do
      size_receivers(PRELUDE, body).should eq([type])
    end
  end
end
