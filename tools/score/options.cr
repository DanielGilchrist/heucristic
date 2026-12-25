require "../../src/heucristic/project_root"
require "./at"
require "./invalid"

module Score
  record Options,
    root : String,
    mode : Mode,
    why : Bool,
    only : String?,
    at : At?,
    verification : Verification?,
    types : Types?,
    defines : Array(String),
    macros : Bool,
    specs : Bool,
    count : Int32?,
    main : String?,
    seed : Int32 do
    enum Mode
      Scan
      Check
      Features
    end

    record Verification, count : Int32, main : String, seed : Int32

    record Types, main : String

    DEFAULT_SEED = 7

    def self.parse(args : Array(String)) : Options | Invalid
      first = args[0]?
      project = first unless first.nil? || first.starts_with?("--")
      root = Heucristic::ProjectRoot.of(project || Dir.current)
      mode = Mode::Scan
      why = false
      macros = true
      specs = false
      only = nil
      at = nil
      count = nil
      typed = false
      main = nil
      seed = DEFAULT_SEED
      defines = Array(String).new

      index = project ? 1 : 0
      while index < args.size
        argument = args[index]
        case argument
        when "--check"
          mode = Mode::Check
        when "--why"
          why = true
        when "--no-macros"
          macros = false
        when "--features"
          mode = Mode::Features
        when "--types"
          typed = true
        when "--specs"
          specs = true
        when "--only", "--main", "--define", "--at", "--verify", "--seed"
          value = args[index + 1]?
          return Invalid.new("#{argument} needs a value") unless value

          index += 1
          case argument
          when "--only"   then only = value
          when "--main"   then main = value
          when "--define" then defines << value
          when "--at"
            parsed = At.parse(value)
            return parsed if parsed.is_a?(Invalid)

            at = parsed
          when "--seed"
            parsed = value.to_i32?
            return Invalid.new("--seed needs a number, got #{value}") unless parsed

            seed = parsed
          else
            count = value.to_i32?
            return Invalid.new("--verify needs a number, got #{value}") unless count
          end
        else
          return Invalid.new("unknown argument #{argument}")
        end
        index += 1
      end

      verification = count && main && count > 0 ? Verification.new(count, main, seed) : nil
      return Invalid.new("--types needs --main") if typed && main.nil?

      types = typed && main ? Types.new(main) : nil
      new(root, mode, why, only, at, verification, types, defines, macros, specs, count, main, seed)
    end
  end
end
