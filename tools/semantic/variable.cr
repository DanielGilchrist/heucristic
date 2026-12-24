require "compiler/requires"
require "../../src/heucristic/index/accessor"
require "../../src/heucristic/index/synthesized"
require "./macro_declarations"

module Semantic
  record Variable, name : String, type : Crystal::Type, file : Crystal::VirtualFile do
    def self.created_in(type : Crystal::Type, declared : MacroDeclarations) : Array(Variable)
      found = Array(Variable).new
      if type.is_a?(Crystal::InstanceVarContainer) && !type.module?
        type.instance_vars.each_value { |variable| add(found, type, variable, declared) }
      end
      if type.is_a?(Crystal::ClassVarContainer)
        type.class_vars.each_value { |variable| add(found, type, variable, declared) }
      end
      found
    end

    private def self.add(
      found : Array(Variable),
      owner : Crystal::Type,
      variable : Crystal::MetaTypeVar,
      declared : MacroDeclarations,
    ) : Nil
      type = variable.type?
      file = declared.file(owner, variable.name) || variable.location.try(&.filename)
      return unless type && file.is_a?(Crystal::VirtualFile)

      found << new(variable.name, type, file) unless indexed?(file)
    end

    private def self.indexed?(file : Crystal::VirtualFile) : Bool
      return false unless known_macro?(file.macro.name)

      outer = file.expanded_location.try(&.filename)
      case outer
      in Crystal::VirtualFile then indexed?(outer)
      in String               then true
      in Nil                  then false
      end
    end

    private def self.known_macro?(name : String) : Bool
      return true unless Heucristic::Index::Accessor.from_name(name).nil?

      Heucristic::Index::Synthesized.from_name(name).try(&.record?) || false
    end
  end
end
