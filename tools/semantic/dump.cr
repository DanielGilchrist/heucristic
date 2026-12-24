require "compiler/requires"
require "../../src/heucristic/index/macro_output"
require "../entry_program"
require "./sites"
require "./header"
require "./macro_declarations"
require "./expansions"
require "./type_name"
require "./variable"

module Semantic
  class Dump
    TOP_LEVEL = "main"

    @type_name : TypeName?

    def initialize(@entry : String, @root : String, @defines : Array(String)) : Nil
      @source = String::Builder.new
      @sites = Array(Heucristic::Index::MacroSite).new
      @private_lines = Hash(Int32, String).new
      @line = 0
      @private_files = Hash(Crystal::Type, String).new.compare_by_identity
    end

    def write(io : IO) : Nil
      started = Time.instant
      program = Crystal::Program.new
      @defines.each { |flag| program.flags << flag }
      program.user_flags.concat(@defines)
      program.define_crystal_constants
      program.filename = @entry
      program.color = false
      program.stdout = STDERR
      program.wants_doc = false
      node, _ = program.top_level_semantic(EntryProgram.parse(program, @entry))
      declared = MacroDeclarations.new(program)
      node.accept(declared)
      collect(program, declared)
      expansions = Expansions.new(program, @root, @entry)
      node.accept(expansions)
      elapsed = Time.instant - started
      Heucristic::Index::MacroOutput.new(
        crystal: Crystal::VERSION,
        elapsed_ms: elapsed.total_milliseconds.round,
        source: @source.to_s,
        sites: @sites,
        private_lines: @private_lines,
        files: files(program),
        expansions: expansions.found,
      ).to_json(io)
    rescue error : Crystal::CodeError
      Heucristic::Index::MacroOutput.new(
        error: error.to_s.lines.first?.try(&.strip) || error.class.name,
        trace: error.to_s,
      ).to_json(io)
    rescue error : Exception
      Heucristic::Index::MacroOutput.new(error: error.message || error.class.name).to_json(io)
    end

    private def collect(program : Crystal::Program, declared : MacroDeclarations) : Nil
      types = all_types(program)
      emit_top_level_macros(program)
      emit_top_level(program)
      program.file_modules.each_value { |file_module| emit_top_level(file_module) }
      types.each do |type|
        next emit_lib(type) if type.is_a?(Crystal::LibType)

        declared_by_macro = macro_declared?(type)
        case type
        in Crystal::Const
          emit_declared(type, "::#{type} = #{constant_value(type.value)}") if declared_by_macro
        in Crystal::AliasType
          aliased = TypeName.written(type.aliased_type)
          emit_declared(type, "alias ::#{type} = #{aliased}") if declared_by_macro
        in Crystal::ModuleType
          declaring = declared_by_macro ? declaring_file(type) : nil
          generated = generated_defs(type, false, declaring) +
                      generated_defs(type.metaclass, true, declaring)
          extended = extended_modules(type)
          macros = generated_macros(type)
          parents = ordered_parents(type, declared)
          variables = Variable.created_in(type, declared)
          if generated.empty? && parents.empty? && extended.empty? && macros.empty? &&
             variables.empty?
            next unless declared_by_macro
          end

          reopen(type, generated, parents, extended, macros, variables, declared_by_macro)
        in Crystal::Type then nil
        end
      end
    end

    private def macro_declared?(type : Crystal::Type) : Bool
      locations = type.locations
      return false if locations.nil? || locations.empty?

      locations.all? { |location| location.filename.is_a?(Crystal::VirtualFile) }
    end

    private def constant_value(value : Crystal::ASTNode) : String
      source = value.to_s
      reparses?(source) ? source : "uninitialized ::Nil"
    end

    private def reparses?(source : String) : Bool
      Crystal::Parser.parse(source)
      true
    rescue Crystal::SyntaxException
      false
    end

    private def files(program : Crystal::Program) : Array(String)
      found = Set(String).new
      program.requires.each { |path| found << path }
      ([program] of Crystal::Type).concat(all_types(program)).each do |type|
        type.locations.try &.each { |location| record_file(location, found) }
        next unless type.is_a?(Crystal::ModuleType)

        type.defs.try &.each_value do |overloads|
          overloads.each { |entry| record_file(entry.def.location, found) }
        end
        type.metaclass.as?(Crystal::ModuleType).try &.defs.try &.each_value do |overloads|
          overloads.each { |entry| record_file(entry.def.location, found) }
        end
      end
      found.to_a.sort!
    end

    private def record_file(location : Crystal::Location?, found : Set(String)) : Nil
      path = location.try(&.original_filename)
      found << path if path
    end

    private def all_types(program : Crystal::Program) : Array(Crystal::Type)
      found = Array(Crystal::Type).new
      pending = [program] of Crystal::Type
      program.file_modules.each do |filename, file_module|
        @private_files[file_module] = filename
        pending << file_module
      end
      while (container = pending.pop?)
        next unless container.is_a?(Crystal::ModuleType)

        declaring = @private_files[container]?
        container.types?.try &.each_value do |type|
          found << type
          @private_files[type] = declaring if declaring
          pending << type
        end
      end
      found
    end

    private def declaring_file(type : Crystal::Type) : Crystal::VirtualFile?
      type.locations.try &.each do |location|
        filename = location.filename
        return filename if filename.is_a?(Crystal::VirtualFile)
      end
      nil
    end

    private def generated_defs(
      type : Crystal::Type,
      metaclass : Bool,
      declaring : Crystal::VirtualFile?,
    ) : Array(Generated)
      found = Array(Generated).new
      return found unless type.is_a?(Crystal::ModuleType)

      type.defs.try &.each_value do |overloads|
        overloads.each do |entry|
          definition = entry.def
          next if definition.name == "allocate"

          location = definition.location
          filename = location.try(&.filename)
          if filename.is_a?(Crystal::VirtualFile)
            found << Generated.new(definition, metaclass, filename, nil)
          elsif declaring && location
            found << Generated.new(definition, metaclass, declaring, location)
          end
        end
      end
      found
    end

    private def ordered_parents(
      type : Crystal::ModuleType,
      declared : MacroDeclarations,
    ) : Array(String)
      return module_parents(type) if declared.includes_into?(type) || project?(type) || shard?(type)

      Array(String).new
    end

    private def shard?(type : Crystal::Type) : Bool
      locations = type.locations
      return false unless locations

      shards = File.join(@root, "lib")
      locations.all? { |location| location.original_filename.try(&.starts_with?(shards)) }
    end

    private def module_parents(type : Crystal::ModuleType) : Array(String)
      parents = type.parents || Array(Crystal::Type).new
      parents.compact_map do |parent|
        next if type.is_a?(Crystal::ClassType) && parent == type.superclass
        next if parent.is_a?(Crystal::ClassType)
        next unless parent.is_a?(Crystal::ModuleType) ||
                    parent.is_a?(Crystal::GenericModuleInstanceType)

        parent.to_s
      end
    end

    private def extended_modules(type : Crystal::ModuleType) : Array(String)
      metaclass = type.metaclass
      return Array(String).new unless metaclass.is_a?(Crystal::ModuleType)

      parents = metaclass.parents || Array(Crystal::Type).new
      parents.compact_map do |parent|
        next unless parent.is_a?(Crystal::NonGenericModuleType)

        parent.to_s
      end
    end

    private def generated_macros(type : Crystal::ModuleType) : Array(Crystal::Macro)
      found = Array(Crystal::Macro).new
      type.macros.try &.each_value do |overloads|
        overloads.each { |entry| found << entry }
      end
      metaclass = type.metaclass
      if metaclass.is_a?(Crystal::ModuleType)
        metaclass.macros.try &.each_value do |overloads|
          overloads.each { |entry| found << entry }
        end
      end
      found
    end

    private def project?(type : Crystal::Type) : Bool
      locations = type.locations
      return false unless locations

      locations.any? do |location|
        path = location.original_filename
        path && path.starts_with?(@root) && !path.starts_with?(File.join(@root, "lib"))
      end
    end

    private def reopen(
      type : Crystal::ModuleType,
      generated : Array(Generated),
      parents : Array(String),
      extended : Array(String),
      macros : Array(Crystal::Macro),
      variables : Array(Variable),
      declared_by_macro : Bool,
    ) : Nil
      mark_private(type)
      if declared_by_macro
        emit_declared(type, Header.declare(type))
      else
        emit(Header.reopen(type))
      end
      if declared_by_macro && type.is_a?(Crystal::EnumType)
        type.types?.try &.each do |name, member|
          emit("  #{name} = #{member.value}") if member.is_a?(Crystal::Const)
        end
      end
      variables.each { |variable| emit_variable(type, variable) }
      parents.reverse_each { |parent| emit("  include ::#{parent}") }
      extended.reverse_each { |parent| emit("  extend ::#{parent}") }
      macros.each { |entry| emit_macro(entry, "  ") }
      generated.each { |item| emit_def(item, type.to_s, "  ") }
      emit("end")
      emit("")
    end

    private def emit_top_level_macros(program : Crystal::Program) : Nil
      program.macros.try &.each_value do |overloads|
        overloads.each do |entry|
          emit_macro(entry, "") if entry.location.try(&.filename).is_a?(Crystal::VirtualFile)
        end
      end
    end

    private def emit_macro(entry : Crystal::Macro, indent : String) : Nil
      emit("#{indent}#{Header.macro(entry)}")
      Header.leaving(entry).try { |leaving| emit("#{indent}  #{leaving}") }
      emit("#{indent}end")
    end

    private def emit_top_level(scope : Crystal::ModuleType) : Nil
      generated_defs(scope, false, nil).each do |item|
        mark_private(scope)
        emit_def(item, TOP_LEVEL, "")
      end
    end

    private def mark_private(type : Crystal::Type) : Nil
      @private_files[type]?.try { |path| @private_lines[@line + 1] = path }
    end

    private def emit_def(
      item : Generated,
      owner : String,
      indent : String,
    ) : Nil
      header = Header.def(item.definition, item.metaclass)
      header.each_line.with_index do |line, index|
        @sites << Sites.of(@line + 1, owner, item) if index.zero?
        emit("#{indent}#{line.chomp}")
      end
      Header.body(item.definition).try { |body| emit("#{indent}  #{body}") }
      emit("#{indent}end")
    end

    private def emit_variable(owner : Crystal::ModuleType, variable : Variable) : Nil
      type_vars = owner.is_a?(Crystal::GenericType) ? owner.type_vars : Array(String).new
      type = type_name.of(variable.type, type_vars)
      return if type.is_a?(TypeName::Private)

      declaration = "#{variable.name} : #{type}"
      return unless reparses?("class Owner\n#{declaration}\nend")

      @sites << Sites.variable(@line + 1, owner, variable)
      emit("  #{declaration}")
    end

    private def type_name : TypeName
      @type_name ||= TypeName.new(@private_files.keys.map(&.to_s).to_set)
    end

    private def emit_lib(type : Crystal::LibType) : Nil
      funs = Array(String).new
      type.defs.try &.each_value do |overloads|
        overloads.each do |overload|
          external = overload.def
          next unless external.is_a?(Crystal::External)
          next if external.external_var?

          fun_def = external.fun_def?
          next unless fun_def && external.location.try(&.filename).is_a?(Crystal::VirtualFile)

          funs << fun_source(fun_def)
        end
      end
      return if funs.empty?
      unless reparses?("lib #{type}\n#{funs.join('\n')}\nend")
        funs.select! { |text| reparses?("lib #{type}\n#{text}\nend") }
      end
      return if funs.empty?

      emit("lib #{type}")
      funs.each { |text| text.each_line { |line| emit(line) } }
      emit("end")
    end

    private def fun_source(fun_def : Crystal::FunDef) : String
      String.build do |io|
        io << "fun " << fun_def.name << " = " << real_name(fun_def.real_name) << '('
        fun_def.args.each_with_index do |arg, index|
          io << ", " if index > 0
          io << arg.name << " : " unless arg.name.empty?
          io << arg.restriction
        end
        io << (fun_def.args.empty? ? "..." : ", ...") if fun_def.varargs?
        io << ')'
        fun_def.return_type.try { |type| io << " : " << type }
      end
    end

    private def real_name(name : String) : String
      name.matches?(/\A[A-Za-z_][A-Za-z0-9_]*\z/) ? name : name.inspect
    end

    private def emit_declared(type : Crystal::Type, text : String) : Nil
      declaring = declaring_file(type)
      @sites << Sites.declaring(@line + 1, type, declaring) if declaring
      mark_private(type)
      emit(text)
    end

    private def emit(text : String) : Nil
      @source << text << '\n'
      @line += text.count('\n') + 1
    end
  end
end
