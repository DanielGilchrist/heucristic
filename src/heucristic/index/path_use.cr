require "./sites"

module Heucristic
  module Index
    record PathUse,
      sites : Sites,
      path : Crystal::Path,
      segment : Int32,
      context : Syntax::Context do
      def self.each_of(sites : Sites, site : Syntax::Uses::PathSite, & : PathUse ->) : Nil
        site.path.names.size.times do |segment|
          yield new(sites, site.path, segment, site.context)
        end
      end

      def name : String
        path.names[segment]
      end

      def named : Array(String)
        path.names[0..segment]
      end

      def syntax : Syntax::Named
        Syntax::Named.new(named, path.global?)
      end

      def location : Crystal::Location?
        start = path.location
        return unless start

        skipped = path.names.first(segment).sum { |before| before.size + 2 }
        skipped += 2 if path.global?
        Crystal::Location.new(
          start.filename, start.line_number, start.column_number + skipped
        )
      end
    end
  end
end
