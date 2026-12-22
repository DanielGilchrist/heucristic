require "compiler/requires"
require "./calls"
require "./output"

module CompilerTypes
  class Dump
    def initialize(@entry : String, root : String, @defines : Array(String)) : Nil
      @calls = Calls.new(File.join(root, "src") + "/")
      @instance_vars = Array(InstanceVar).new
    end

    def output : Output
      program = Crystal::Program.new
      @defines.each { |flag| program.flags << flag }
      program.user_flags.concat(@defines)
      program.define_crystal_constants
      program.filename = @entry
      program.color = false
      parser = Crystal::Parser.new(%(require "prelude"\n) + File.read(@entry))
      parser.filename = @entry
      @calls.walk(program.semantic(program.normalize(parser.parse), cleanup: false))
      types_in(program) { |type| collect(type) }
      Output.new(@instance_vars, @calls.found)
    end

    private def types_in(container : Crystal::Type, & : Crystal::Type ->) : Nil
      pending = [container] of Crystal::Type
      while (current = pending.pop?)
        yield current
        current.types?.try { |nested| pending.concat(nested.values) }
      end
    end

    private def collect(type : Crystal::Type) : Nil
      @calls.walk(type.value) if type.is_a?(Crystal::Const)
      if type.is_a?(Crystal::ClassVarContainer)
        type.class_vars.each_value { |variable| initialized(variable.initializer) }
      end
      if type.is_a?(Crystal::InstanceVarInitializerContainer)
        type.instance_vars_initializers.try &.each { |found| @calls.walk(found.value) }
      end
      instance_vars(type) if type.is_a?(Crystal::InstanceVarContainer) && declares_own?(type)
    end

    private def declares_own?(type : Crystal::Type) : Bool
      return false if type.module?

      !(type.is_a?(Crystal::NonGenericClassType) && type.extern?)
    end

    private def instance_vars(type : Crystal::InstanceVarContainer) : Nil
      type.instance_vars.each_value do |variable|
        known = variable.type?
        @instance_vars << InstanceVar.new(type.to_s, variable.name, known.to_s) if known
      end
    end

    private def initialized(initializer : Crystal::ClassVarInitializer?) : Nil
      @calls.walk(initializer.node) if initializer
    end
  end
end
