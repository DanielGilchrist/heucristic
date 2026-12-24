require "compiler/requires"

module Semantic
  class TypeName
    CONSTANT = /(?<![\w:])[A-Z]\w*(?!\w|: )/

    MODULE_CLASS = /(?<!:):Module\b/

    record Private, name : String

    def self.written(type : Crystal::Type) : String
      type.to_s.gsub(MODULE_CLASS, ".class")
    end

    def initialize(@private_names : Set(String)) : Nil
    end

    def of(type : Crystal::Type, type_vars : Array(String)) : String | Private
      text = TypeName.written(type).delete('+')
      text.scan(/[A-Z][\w:]*/) do |match|
        return Private.new(match[0]) if @private_names.includes?(match[0])
      end
      text.gsub(CONSTANT) { |name| type_vars.includes?(name) ? name : "::#{name}" }
    end
  end
end
