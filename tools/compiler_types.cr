require "./compiler_types/dump"

module CompilerTypes
  def self.run(args : Array(String)) : Int32
    entry = args[0]?
    root = args[1]?
    unless entry && root
      STDERR.puts "usage: compiler-types <entry file> <project root> [-Dflag ...]"
      return 2
    end

    defines = args[2..].compact_map(&.lchop?("-D"))
    Dump.new(File.expand_path(entry), File.expand_path(root), defines).output.to_json(STDOUT)
    0
  rescue error : Crystal::CodeError
    STDERR.puts error.to_s
    1
  end
end

exit CompilerTypes.run(ARGV)
