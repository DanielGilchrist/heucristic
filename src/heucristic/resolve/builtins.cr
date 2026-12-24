require "../syntax/type"
require "../index/identity"

module Heucristic
  module Resolve
    module Builtins
      record NoSuperclass
      record InstanceVar, owner : String, name : String, type : String
      record NotBuiltin
      record Generic, name : String, type_vars : Array(String), splat_index : Int32?

      GENERICS = [
        Generic.new("Tuple", ["T"], 0),
        Generic.new("NamedTuple", ["T"], 0),
        Generic.new("Proc", ["T", "R"], 0),
        Generic.new("Union", ["T"], 0),
        Generic.new("Pointer", ["T"], nil),
        Generic.new("StaticArray", ["T", "N"], nil),
      ]

      ROOTS = {"Object", "NoReturn", "Void", "Enumerable", "Indexable", "Crystal"}

      SUPERCLASSES = {
        {"Reference", "Object"}, {"Value", "Object"}, {"Number", "Value"}, {"Nil", "Value"},
        {"Bool", "Value"}, {"Char", "Value"}, {"Int", "Number"}, {"Int8", "Int"}, {"UInt8", "Int"},
        {"Int16", "Int"}, {"UInt16", "Int"}, {"Int32", "Int"}, {"UInt32", "Int"}, {"Int64", "Int"},
        {"UInt64", "Int"}, {"Int128", "Int"}, {"UInt128", "Int"}, {"Float", "Number"},
        {"Float32", "Float"}, {"Float64", "Float"}, {"Symbol", "Value"}, {"Pointer", "Value"},
        {"Tuple", "Value"}, {"NamedTuple", "Value"}, {"StaticArray", "Value"},
        {"String", "Reference"}, {"Class", "Value"}, {"Struct", "Value"}, {"Array", "Reference"},
        {"Hash", "Reference"}, {"Regex", "Reference"}, {"Range", "Struct"}, {"Slice", "Struct"},
        {"Exception", "Reference"}, {"Enum", "Value"}, {"Proc", "Value"}, {"Union", "Value"},
      }

      INSTANCE_VARS = {
        InstanceVar.new("String", "@bytesize", "Int32"),
        InstanceVar.new("String", "@length", "Int32"),
        InstanceVar.new("String", "@c", "UInt8"),
        InstanceVar.new("StaticArray", "@buffer", "T"),
      }

      SUMMARIES = {
        "NoReturn" => "the type of an expression that never returns",
        "Void"     => "C's void, only meaningful in lib bindings and behind a pointer",
      }

      WITHOUT_CONSTRUCTOR = {"Nil", "Bool", "Char", "Symbol"}

      ABSTRACT = {"Object", "Value", "Number", "Int", "Float", "Struct", "Enum"}

      CONSTANTS = {
        "Crystal::BUILD_COMMIT", "Crystal::BUILD_DATE", "Crystal::CACHE_DIR",
        "Crystal::DEFAULT_PATH", "Crystal::DESCRIPTION", "Crystal::PATH", "Crystal::VERSION",
        "Crystal::LLVM_VERSION", "Crystal::HOST_TRIPLE", "Crystal::TARGET_TRIPLE",
        "Crystal::LIBRARY_PATH", "Crystal::LIBRARY_RPATH", "Crystal::USER_FLAGS",
        "Crystal::ALL_FLAGS", "ARGC_UNSAFE", "ARGV_UNSAFE",
      }

      SPECIAL_VARIABLES = {
        {"$~", {"Regex", "MatchData"}},
        {"$?", {"Process", "Status"}},
      }

      NILABLE_STRING_CONSTANTS = {"Crystal::BUILD_COMMIT"}
      STRING_ARRAY_CONSTANTS   = {"Crystal::USER_FLAGS", "Crystal::ALL_FLAGS"}

      def self.includes?(name : String) : Bool
        ROOTS.includes?(name) || SUPERCLASSES.any? { |entry| entry[0] == name }
      end

      def self.constructible?(identity : Index::Identity) : Bool
        case identity
        in Index::Public      then !WITHOUT_CONSTRUCTOR.includes?(identity.name)
        in Index::FilePrivate then true
        end
      end

      def self.abstract?(name : String) : Bool
        ABSTRACT.includes?(name)
      end

      def self.abstract?(identity : Index::Identity) : Bool
        case identity
        in Index::Public      then abstract?(identity.name)
        in Index::FilePrivate then false
        end
      end

      def self.summary(name : String) : String?
        SUMMARIES[name]?
      end

      def self.constant?(name : String) : Bool
        CONSTANTS.includes?(name)
      end

      def self.constant_type(name : String) : Syntax::Type?
        return unless constant?(name)
        return Syntax::Named.of(:int32) if name == "ARGC_UNSAFE"
        if name == "ARGV_UNSAFE"
          return applied(:pointer, applied(:pointer, Syntax::Named.of(:u_int8)))
        end

        string = Syntax::Named.of(:string)
        return Syntax::Nilable.new(string) if NILABLE_STRING_CONSTANTS.includes?(name)
        STRING_ARRAY_CONSTANTS.includes?(name) ? applied(:array, string) : string
      end

      def self.special_variable(name : String) : Syntax::Type?
        entry = SPECIAL_VARIABLES.find { |known| known[0] == name }
        entry ? Syntax::Named.new(entry[1].to_a, true) : nil
      end

      def self.instance_var(owner : Index::Identity, name : String) : Syntax::Type | NotBuiltin
        case owner
        in Index::Public
          entry = INSTANCE_VARS.find { |known| known.owner == owner.name && known.name == name }
          entry ? Syntax::Named.new([entry.type], false) : NotBuiltin.new
        in Index::FilePrivate then NotBuiltin.new
        end
      end

      def self.type_vars(name : String) : Array(String)
        GENERICS.find(&.name.==(name)).try(&.type_vars) || Array(String).new
      end

      def self.splat_index(name : String) : Int32?
        GENERICS.find(&.name.==(name)).try(&.splat_index)
      end

      def self.superclass(name : String) : String | NoSuperclass
        entry = SUPERCLASSES.find { |candidate| candidate[0] == name }
        entry ? entry[1] : NoSuperclass.new
      end

      private def self.applied(generic : CoreType, argument : Syntax::Type) : Syntax::Type
        named = Array(Syntax::Generic::NamedArgument).new
        Syntax::Generic.new(Syntax::Named.of(generic), [argument] of Syntax::Type, named)
      end
    end
  end
end
