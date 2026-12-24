require "../../spec_helper"
require "../../support/renamed"

private SIZED = <<-CR
  class Sized
    getter size : Int32 = 1
    getter? ready : Bool = true
    def_equals size, ready?
    def_hash :size, "size", @size
  end

  class Other
    getter size : Int32 = 1
    def_equals_and_hash size
  end

  Sized.new.size
  CR

private PERM = <<-CR
  class Read
  end

  @[Flags]
  enum Perm
    Read
    WriteAll
  end

  Perm.flags(Read, WriteAll)
  Perm[Read, :write_all, :read]
  Read.new
  Perm::Read
  CR

describe Heucristic::Server::Loop, "rename in a macro's arguments" do
  it "renames the fields a class compares and hashes" do
    before, middle, after = SIZED.partition("class Other")
    renamed_after = after.sub("Sized.new.size", "Sized.new.width")
    expected = before.gsub("size", "width") + middle + renamed_after
    {"getter ‸size", "def_equals ‸size"}.each do |place|
      renamed(SIZED.sub(place.delete('‸'), place), "width").should eq(expected)
    end
    renamed(SIZED.sub("getter? ready", "getter? rea‸dy"), "done").should eq(
      SIZED.gsub("ready", "done")
    )
  end

  it "renames the members a flags enum combines, and no type of the same name" do
    expected = PERM.sub("  Read\n  WriteAll", "  Look\n  WriteAll").sub("flags(Read", "flags(Look")
      .sub("Perm[Read", "Perm[Look").sub(":read]", ":look]").sub("Perm::Read", "Perm::Look")
    {"Perm::‸Read", "flags(‸Read", "Perm[‸Read", ":‸read]"}.each do |place|
      renamed(PERM.sub(place.delete('‸'), place), "Look").should eq(expected)
    end
    type = PERM.sub("class Read", "class Look").sub("\nRead.new", "\nLook.new")
    renamed(PERM.sub("class Read", "class ‸Read"), "Look").should eq(type)
    renamed(PERM.sub("  WriteAll", "  ‸WriteAll"), "Store").should eq(
      PERM.gsub("WriteAll", "Store").gsub("write_all", "store")
    )
  end
end
