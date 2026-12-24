require "compiler/requires"
require "../../src/heucristic/index/macro_tail"
require "./scoped_yields"

module Semantic
  module Header
    extend self

    def reopen(type : Crystal::ModuleType) : String
      keyword = case type
                in Crystal::EnumType   then "enum"
                in Crystal::ClassType  then type.struct? ? "struct" : "class"
                in Crystal::ModuleType then "module"
                end
      "#{keyword} ::#{type}"
    end

    def declare(type : Crystal::ModuleType) : String
      header = reopen(type)
      return header unless type.is_a?(Crystal::ClassType)

      superclass = type.superclass
      return header unless superclass
      return header if superclass.to_s.in?("Reference", "Struct", "Object", "Value", "Enum")

      "#{header} < ::#{superclass}"
    end

    def macro(definition : Crystal::Macro) : String
      header = Crystal::Macro.new(
        definition.name,
        definition.args,
        Crystal::Nop.new,
        definition.block_arg,
        definition.splat_index,
        definition.double_splat,
      )
      header.to_s.lines.first.chomp
    end

    def leaving(definition : Crystal::Macro) : String?
      tails = Heucristic::Index::MacroTail.of(definition).map do |tail|
        case tail
        in Heucristic::Index::MacroTail::Leaves then "return"
        in Heucristic::Index::MacroTail::Calls  then tail.name
        in Heucristic::Index::MacroTail::Open   then return
        end
      end
      tails.uniq!
      tails.reverse.reduce { |rest, tail| "{% if true %}#{tail}{% else %}#{rest}{% end %}" }
    end

    SCOPED_YIELD = "with uninitialized ::NoReturn yield"

    def body(definition : Crystal::Def) : String?
      return SCOPED_YIELD if ScopedYields.within?(definition)
      return if definition.return_type || definition.block_arity || !definition.args.empty?

      body = definition.body
      body.name if body.is_a?(Crystal::InstanceVar)
    end

    def def(definition : Crystal::Def, metaclass : Bool) : String
      header = Crystal::Def.new(
        definition.name,
        definition.args,
        Crystal::Nop.new,
        metaclass ? Crystal::Var.new("self") : nil,
        definition.block_arg,
        definition.return_type,
        false,
        definition.block_arity,
        false,
        definition.splat_index,
        definition.double_splat,
        definition.free_vars,
      )
      header.visibility = definition.visibility
      text = header.to_s
      text.ends_with?("\nend") ? text[0...-4] : text
    end
  end
end
