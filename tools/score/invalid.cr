module Score
  record Invalid, reason : String do
    def report : Int32
      STDERR.puts "score: #{reason}"
      STDERR.puts "usage: score [<project>] [--check [--why] [--only <suffix>]] " \
                  "[--at <file>:<line>[:<column>]] [--verify <count> --main <file> [--seed <n>]] " \
                  "[--types --main <file>] " \
                  "[--define <flag>]... [--no-macros] " \
                  "[--features [--specs] [--verify <count> [--main <file>] [--seed <n>]]]"
      1
    end
  end
end
