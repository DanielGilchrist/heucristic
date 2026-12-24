require "../../spec_helper"

private ROOT      = "/project"
private WRITTEN   = "record Point, x : Int32\nPoint.new(1)"
private GENERATED = "struct ::Point\nend"

private class RecordCall
  include Heucristic::Server::MacroLookup

  def site_of(entry : Heucristic::Index::Entry) : Heucristic::Index::MacroSite?
    return unless Heucristic::Index::MacroTarget.generated?(entry.path)

    Heucristic::Index::MacroSite.new(
      1, "Point", "record", false, "record", nil, nil, "#{ROOT}/a.cr", 1, 1
    )
  end

  def provenance(entry : Heucristic::Index::Entry, root : String) : String?
  end

  def hint : String
    ""
  end
end

private def parsed(source : String, path : String) : Crystal::ASTNode
  tree = Heucristic::Syntax.parse(source, path)
  raise "does not parse" if tree.is_a?(Heucristic::Syntax::Broken)

  tree
end

describe Heucristic::Server::Renaming do
  it "leaves the macro call alone when a macro also generates the type" do
    path = "#{ROOT}/a.cr"
    text = Heucristic::Document::Text.new(WRITTEN)
    tree = parsed(WRITTEN, path)
    workspace = Heucristic::Index::Workspace.new
    {path => WRITTEN, Heucristic::Index::MacroTarget::Main.generated_path => GENERATED}
      .each do |file, source|
        workspace.update(Heucristic::Index::Collector.collect(
          file, Heucristic::Document::Text.new(source), parsed(source, file), SPEC_CRYSTAL
        ))
      end
    workspace.update_sites(Heucristic::Index::Sites.of(path, text, tree, SPEC_CRYSTAL))

    types = Heucristic::Resolve::Types.new(workspace)
    methods = Heucristic::Resolve::Methods.new(workspace, types)
    receiver = Heucristic::Resolve::Receiver.new(
      workspace, Heucristic::Index::Shims.new, types, methods
    )
    references = Heucristic::Server::References.new(workspace, types, methods, receiver)
    sources = Heucristic::Server::SourcePaths.new
    answerer = Heucristic::Server::Answerer.new(
      workspace, types, methods, receiver,
      Heucristic::Server::ParameterHint.new(workspace, types, receiver, references),
      RecordCall.new, sources
    )
    symbols = Heucristic::Server::MemberSymbols.new(
      workspace, Heucristic::Resolve::Autocasts.new(types, methods, receiver)
    )
    renaming = Heucristic::Server::Renaming.new(
      workspace, types, methods, references, answerer, sources, symbols
    )

    target = Heucristic::Syntax::Cursor.find(
      tree, Heucristic::Document::Point.new(2, 1), path, SPEC_CRYSTAL, text
    )
    raise "no target" if target.is_a?(Heucristic::Syntax::NoTarget)

    located = Heucristic::Server::Located.new("file://#{path}", tree, text, path, target)
    entries = answerer.answer(target, path, text, ROOT).entries
    entries.size.should eq(2)
    plan = renaming.of(located, entries, ROOT, Heucristic::Server::Everywhere.new) { text }
    raise "nothing to rename" unless plan.is_a?(Heucristic::Server::Renaming::Plan)

    edit = Heucristic::Server::Rename.edits(plan.spots, new_name: "Place")
    raise edit.reason if edit.is_a?(Heucristic::Server::Rename::Refused)

    starts = edit.changes.try(&.values.flatten.map(&.range.start))
    starts.try(&.map { |start| {start.line, start.character} }).should eq([{0, 7}, {1, 0}])
  end
end
