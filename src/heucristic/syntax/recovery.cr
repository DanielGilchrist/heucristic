require "../document/text"
require "./broken"
require "./recovered"
require "./recovery_search"
require "./repair"
require "./scan_frame"
require "./scan_scope"

module Heucristic
  module Syntax
    module Recovery
      extend self

      CLOSER   = /expecting token '([\)\]\}])'/
      HEREDOC  = /can't find "(\w+)"/
      BRACKETS = ["}", ")", "]"]

      def recover(source : String, path : String) : Crystal::ASTNode | Recovered | Broken
        first = Syntax.parse(source, path)
        return first unless first.is_a?(Broken)

        RecoverySearch.new(path, first).run(source) || first
      end

      def candidates(broken : Broken, source : String) : Array(Repair)
        message = broken.message
        if (match = message.match(CLOSER))
          closer = match[1]
          description = "closed the bracket `#{closer}`"
          return [
            at_error(description, broken, source, closer), at_end(description, source, closer),
          ].compact
        end
        if (closer = literal_closer(message))
          return [at_end("closed the bracket `#{closer}`", source, closer)]
        end
        if block_end?(message)
          return [at_end("closed a block with `end`", source, "\nend")]
        end
        if message.includes?("can't define def inside def")
          return [before_def(broken.at.line, source)].compact
        end
        if message.includes?("unterminated call") || message.includes?("unexpected token: EOF")
          closers = BRACKETS.map do |bracket|
            at_end("closed the bracket `#{bracket}`", source, bracket)
          end
          return [at_end("filled an empty expression with `nil`", source, " nil")] + closers
        end
        if message.includes?("Unterminated string literal")
          return [string_repair(source)].compact
        end
        if (match = message.match(HEREDOC))
          return [at_end("closed the heredoc `#{match[1]}`", source, "\n#{match[1]}\n")]
        end
        Array(Repair).new
      end

      def apply(source : String, repair : Repair) : String
        bytes = source.to_slice
        String.build do |io|
          io.write(bytes[0, repair.offset])
          io << repair.text
          io.write(bytes[repair.offset, bytes.size - repair.offset])
        end
      end

      private def literal_closer(message : String) : String?
        if message.includes?("unterminated hash literal")
          "}"
        elsif message.includes?("unterminated array literal")
          "]"
        end
      end

      private def block_end?(message : String) : Bool
        message.includes?("expecting identifier 'end', not 'EOF'") ||
          message.includes?("expecting when, else or end") ||
          message.includes?("unterminated macro")
      end

      private def before_def(def_line : Int32, source : String) : Repair?
        previous = def_line - 2
        return if previous < 0

        start, stop = line_bounds(source, previous)
        bytes = source.to_slice[start, stop - start]
        blank = bytes.all? { |byte| byte == 32_u8 || byte == 9_u8 }
        Repair.new("closed a def on line #{previous + 1}", stop, blank ? "end" : "; end")
      end

      private def string_repair(source : String) : Repair?
        line = open_string_line(source)
        return unless line

        Repair.new("closed a string on line #{line + 1}", line_end(source, line), "\"")
      end

      private def at_error(
        description : String,
        broken : Broken,
        source : String,
        text : String,
      ) : Repair?
        document = Document::Text.new(source)
        position = document.position(broken.at)
        return if position.is_a?(Document::OutOfRange)

        offset = document.offset(position)
        return if offset.is_a?(Document::OutOfRange)

        Repair.new(description, offset, text)
      end

      private def at_end(description : String, source : String, text : String) : Repair
        Repair.new(description, source.bytesize, text)
      end

      private def line_bounds(source : String, line : Int32) : Tuple(Int32, Int32)
        stop = line_end(source, line)
        start = line.zero? ? 0 : line_end(source, line - 1) + 1
        {start, stop}
      end

      private def line_end(source : String, line : Int32) : Int32
        bytes = source.to_slice
        current = 0
        bytes.each_with_index do |byte, index|
          next unless byte == 10_u8

          return index if current == line

          current += 1
        end
        bytes.size
      end

      private def open_string_line(source : String) : Int32?
        bytes = source.to_slice
        frames = Array(ScanFrame).new
        line = 0
        index = 0
        while index < bytes.size
          byte = bytes[index]
          next_byte = bytes[index + 1]?
          line += 1 if byte == 10_u8
          top = frames.last?

          if top && top.scope.string?
            if byte == 92_u8
              index += 2
              next
            elsif byte == 34_u8
              frames.pop
            elsif byte == 35_u8 && next_byte == 123_u8
              frames << ScanFrame.new(ScanScope::Interpolation, line, 0)
              index += 2
              next
            end
          elsif top
            if byte == 34_u8
              frames << ScanFrame.new(ScanScope::String, line, 0)
            elsif byte == 123_u8
              frames[-1] = ScanFrame.new(ScanScope::Interpolation, top.line, top.depth + 1)
            elsif byte == 125_u8
              if top.depth.zero?
                frames.pop
              else
                frames[-1] = ScanFrame.new(ScanScope::Interpolation, top.line, top.depth - 1)
              end
            end
          elsif byte == 35_u8
            while index + 1 < bytes.size && bytes[index + 1] != 10_u8
              index += 1
            end
          elsif byte == 34_u8
            frames << ScanFrame.new(ScanScope::String, line, 0)
          end
          index += 1
        end

        open = frames.last?
        open.line if open && open.scope.string?
      end
    end
  end
end
