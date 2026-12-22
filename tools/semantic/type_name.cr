require "compiler/requires"

module Semantic
  class TypeName
    CONSTANT = /(?<![\w:])[A-Z]\w*(?!\w|: )/

    record Private, name : String

    def initialize(@private_names : Set(String)) : Nil
    end

    def of(type : Crystal::Type, type_vars : Array(String)) : String | Private
      text = type.to_s.delete('+')
      text.scan(/[A-Z][\w:]*/) do |match|
        return Private.new(match[0]) if @private_names.includes?(match[0])
      end
      text.gsub(CONSTANT) { |name| type_vars.includes?(name) ? name : "::#{name}" }
    end
  end
end
