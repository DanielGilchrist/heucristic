require "../../spec_helper"

private USER_SOURCE = "class User\n  def email : String\n  end\nend\n"

private def file(
  path : String,
  source : String,
  private_lines : Hash(Int32, String) = Hash(Int32, String).new,
) : Heucristic::Index::File
  tree = Heucristic::Syntax.parse(source, path)
  raise "unexpected syntax error" unless tree.is_a?(Crystal::ASTNode)

  Heucristic::Index::Collector.collect(
    path, Heucristic::Document::Text.new(source), tree, SPEC_CRYSTAL,
    Heucristic::Index::GeneratedPrivacy.new(private_lines)
  )
end

private def merged_names(twin_path : String, loaded : Set(String)) : Array(String)
  workspace = Heucristic::Index::Workspace.new
  workspace.update(file(twin_path, USER_SOURCE))
  generated = file("<macros>", "class ::User\n  def email : String\n  end\nend\n")
  files = Heucristic::Index::LoadedFiles.new(loaded, Array(String).new)

  sites = Array(Heucristic::Index::MacroSite).new
  shims = Heucristic::Index::Shims.new
  merged = Heucristic::Index::Generated.merge(generated, sites, workspace, shims, files)
  merged.defs.map(&.name)
end

private def merged_against(loaded_source : String, generated_source : String) : Array(String)
  workspace = Heucristic::Index::Workspace.new
  workspace.update(file("src/user.cr", loaded_source))
  merge_into(workspace, file("<macros>", generated_source)).defs.map(&.name)
end

private def merge_into(
  workspace : Heucristic::Index::Workspace,
  generated : Heucristic::Index::File,
) : Heucristic::Index::File
  Heucristic::Index::Generated.merge(
    generated, Array(Heucristic::Index::MacroSite).new, workspace, Heucristic::Index::Shims.new,
    Heucristic::Index::LoadedFiles.new(Set{"src/user.cr"}, Array(String).new)
  )
end

private def same_name_defs(owner : String, count : Int32) : String
  String.build do |io|
    io << "class " << owner << '\n'
    count.times { |index| io << "  def ==(other : Type" << index << ")\n  end\n" }
    io << "end\n"
  end
end

private def owner_of(owner : Heucristic::Index::Owner) : String
  case owner
  in Heucristic::Index::FilePrivate then "#{owner.name} in #{owner.path}"
  in Heucristic::Index::Public      then owner.name
  in Heucristic::Index::TopLevel    then "top level"
  end
end

describe Heucristic::Index::GeneratedPrivacy do
  source = <<-CR
    class ::Foo
      include ::M
      def one : ::Int32
      end
      class Inner
      end
    end
    class ::Foo::Query
      include ::M
      @kept : ::Int32
    end
    alias ::Foo::Name = ::String
    ::Foo::SIZE = 1
    class ::Foo
      include ::M
    end
    CR

  it "gives each line the file its type is private to, even when files share the name" do
    found = file("<macros>", source, {1 => "a.cr", 8 => "b.cr", 12 => "a.cr", 13 => "b.cr"})

    found.namespaces.map { |entry| owner_of(entry.identity) }.should eq(
      ["Foo in a.cr", "Foo::Inner in a.cr", "Foo::Query in b.cr", "Foo"]
    )
    found.mixins.map { |entry| owner_of(entry.owner) }.should eq(
      ["Foo in a.cr", "Foo::Query in b.cr", "Foo"]
    )
    found.defs.map { |entry| owner_of(entry.owner) }.should eq(["Foo in a.cr"])
    found.instance_vars.map { |entry| owner_of(entry.owner) }.should eq(["Foo::Query in b.cr"])
    found.aliases.map { |entry| owner_of(entry.identity) }.should eq(["Foo::Name in a.cr"])
    found.constants.map { |entry| owner_of(entry.identity) }.should eq(["Foo::SIZE in b.cr"])
  end

  it "keeps a private top-level method to its file" do
    found = file("<macros>", "def one\nend\ndef two\nend", {1 => "a.cr"})
    found.defs.map(&.private_path).should eq(["a.cr", nil])
  end
end

describe Heucristic::Index::Generated do
  it "keeps a generated def whose twin sits in a file the compiler never loaded" do
    merged_names("lib/cache/spec/user_spec.cr", Set(String).new).should eq(["email"])
  end

  it "drops a generated def already declared in a file the compiler loaded" do
    merged_names("src/user.cr", Set{"src/user.cr"}).should be_empty
  end

  it "keeps a method private to one file when another file declares its twin" do
    workspace = Heucristic::Index::Workspace.new
    workspace.update(file("src/user.cr", "def made\nend\n"))
    {"src/user.cr" => 0, "src/other.cr" => 1}.each do |path, count|
      generated = file("<macros>", "def made\nend\n", {1 => path})
      merge_into(workspace, generated).defs.size.should eq(count)
    end
  end

  it "keeps a generated def whose loaded twin restricts its parameter differently" do
    merged_against(
      "class User\n  def email(name : String)\n  end\nend\n",
      "class ::User\n  def email(name : Int32)\n  end\nend\n",
    ).should eq(["email"])
  end

  it "drops a generated def whose loaded twin differs only in its block's restriction" do
    merged_against(
      "class User\n  def each(&block : String ->)\n  end\nend\n",
      "class ::User\n  def each(&block : Int32 ->)\n  end\nend\n",
    ).should be_empty
  end

  it "drops a generated def whose loaded twin is keyword only, crystal 1.22 keeps one" do
    merged_against(
      "class User\n  def email(*, name : String)\n  end\nend\n",
      "class ::User\n  def email(name : String)\n  end\nend\n",
    ).should be_empty
  end

  it "compares generated defs against many same-named loaded defs without building strings" do
    generated = file("<macros>", same_name_defs("::Other", 50))
    small = Heucristic::Index::Workspace.new
    small.update(file("src/user.cr", same_name_defs("User", 20)))
    large = Heucristic::Index::Workspace.new
    large.update(file("src/user.cr", same_name_defs("User", 200)))
    assert_constant_allocation(small, large) { |workspace| merge_into(workspace, generated) }
  end

  it "types the == a def_equals expansion generates as Bool, other generated defs untouched" do
    generated = file(
      "<macros>", "class ::Node\n  def ==(other : self)\n  end\n\n  def other(x)\n  end\nend\n"
    )
    site = Heucristic::Index::MacroSite.new(
      2, "Node", "==", false, "def_equals_and_hash", nil, nil, nil, nil, nil
    )
    files = Heucristic::Index::LoadedFiles.new(Set(String).new, Array(String).new)
    workspace = Heucristic::Index::Workspace.new
    shims = Heucristic::Index::Shims.new
    merged = Heucristic::Index::Generated.merge(
      generated, [site], workspace, shims, files
    )
    returns = merged.defs.map(&.return_type.to_s)
    returns.should eq(["::Bool", "Heucristic::Index::Unrestricted()"])
  end

  {
    {"nothing", "", true},
    {"an assignment in a method", "def fill\n    @count = nil\n  end", true},
    {"a parameter", "def initialize(@count)\n  end", true},
    {"a declaration of another variable", "@total : Int64?", true},
    {"a declaration", "@count : Int64?", false},
    {"a value at type level", "@count = 1", false},
  }.each do |situation, body, kept|
    it "#{kept ? "keeps" : "drops"} a generated variable when the source has #{situation}" do
      workspace = Heucristic::Index::Workspace.new
      workspace.update(file("src/user.cr", "class User\n  #{body}\nend\n"))
      generated = file("<macros>", "class ::User\n  @count : ::Int32\nend\n")

      names = merge_into(workspace, generated).instance_vars.map(&.name)
      names.should eq(kept ? ["@count"] : Array(String).new)
    end
  end
end

describe Heucristic::Index::Generated, "a constructor a macro writes" do
  it "keeps it for a module, which the compiler never gives one" do
    source = "module ::Routes\n  def self.new(*args)\n  end\nend\n"
    merged_against(USER_SOURCE, source).should eq(["new"])
  end

  it "drops it for a class, where it comes from the initialize" do
    source = "class ::User\n  def self.new(name : String)\n  end\nend\n"
    merged_against(USER_SOURCE, source).should eq(Array(String).new)
  end
end
