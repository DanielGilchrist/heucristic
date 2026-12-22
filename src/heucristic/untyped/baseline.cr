require "../disk"
require "./key"

module Heucristic
  module Untyped
    class Baseline
      record Malformed, path : String, line : Int32, text : String

      getter keys : Set(Key)

      def self.empty : Baseline
        new(Set(Key).new)
      end

      def self.load(path : String) : Baseline | Malformed | Disk::Unreadable
        return empty unless File.exists?(path)

        text = Disk.read(path)
        case text
        in Disk::Unreadable then text
        in String           then parse(text, path)
        end
      end

      def self.parse(text : String, path : String) : Baseline | Malformed
        keys = Set(Key).new
        text.each_line.with_index(1) do |line, number|
          next if line.blank?

          key = key(line)
          return Malformed.new(path, number, line) unless key

          keys << key
        end
        new(keys)
      end

      def self.render(keys : Enumerable(Key)) : String
        String.build do |io|
          keys.map(&.to_s).uniq!.sort!.each { |line| io << line << '\n' }
        end
      end

      def initialize(@keys : Set(Key)) : Nil
      end

      def includes?(key : Key) : Bool
        @keys.includes?(key)
      end

      def stale(current : Enumerable(Key)) : Array(Key)
        (@keys - current.to_set).to_a
      end

      private def self.key(line : String) : Key?
        kind, _, rest = line.partition(' ')
        return if rest.empty? || rest != rest.strip

        case kind
        when "return" then MissingReturn.new(rest)
        when "shim"   then MissingShim.new(rest)
        when "ivar"   then ivar(rest)
        end
      end

      private def self.ivar(rest : String) : UndeclaredIvar?
        owner, _, name = rest.partition(' ')
        return if owner.empty? || name.size < 2 || !name.starts_with?('@') || name.includes?(' ')

        UndeclaredIvar.new(owner, name)
      end
    end
  end
end
