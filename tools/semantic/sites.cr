require "compiler/requires"
require "../../src/heucristic/index/macro_site"
require "./generated"
require "./variable"

module Semantic
  module Sites
    def self.of(
      line : Int32,
      owner : String,
      item : Generated,
    ) : Heucristic::Index::MacroSite
      build(
        line, owner, item.definition.name, item.metaclass, item.file,
        item.origin || real_location(item.file.expanded_location)
      )
    end

    def self.declaring(
      line : Int32,
      type : Crystal::Type,
      file : Crystal::VirtualFile,
    ) : Heucristic::Index::MacroSite
      expanded = real_location(file.expanded_location)
      build(line, type.to_s, file.macro.name, false, file, expanded)
    end

    def self.variable(
      line : Int32,
      owner : Crystal::Type,
      variable : Variable,
    ) : Heucristic::Index::MacroSite
      file = variable.file
      expanded = real_location(file.expanded_location)
      build(line, owner.to_s, variable.name, false, file, expanded)
    end

    def self.build(
      line : Int32,
      owner : String,
      name : String,
      metaclass : Bool,
      file : Crystal::VirtualFile,
      expanded : Crystal::Location?,
    ) : Heucristic::Index::MacroSite
      macro_location = file.macro.location
      Heucristic::Index::MacroSite.new(
        line,
        owner,
        name,
        metaclass,
        file.macro.name,
        macro_location.try(&.original_filename),
        macro_location.try(&.line_number),
        expanded.try(&.original_filename),
        expanded.try(&.line_number),
        expanded.try(&.column_number),
      )
    end

    def self.real_location(location : Crystal::Location?) : Crystal::Location?
      while location && (filename = location.filename).is_a?(Crystal::VirtualFile)
        location = filename.expanded_location
      end
      location
    end
  end
end
