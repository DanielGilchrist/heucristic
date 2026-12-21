require "../check/finding"
require "../index/sites"
require "./fix"
require "./gap"
require "./problem"
require "./roots"

module Heucristic
  module Untyped
    class Inline
      def initialize(@receiver : Resolve::Receiver, @roots : Roots) : Nil
      end

      def findings(sites : Index::Sites) : Array(Check::Finding)
        found = Array(Check::Finding).new
        return found unless @roots.surveys?(sites.path)

        @receiver.focus(sites.path)
        sites.calls.each do |site|
          fix = Fix.of(site.call, site.context, @receiver)
          next if fix.nil? || inherited?(site, fix)

          gap = Gap.new(fix, Array(Site).new)
          section = gap.section(@roots)
          next unless section.fixable?
          next unless (location = site.call.name_location)
          next unless (span = sites.text.span_at(location, site.call.name_size))

          found << Check::Finding.new(:untyped, Problem.of(section, gap), span)
        end
        found
      end

      private def inherited?(site : Syntax::Uses::CallSite, fix : Gap::Fixable) : Bool
        object = site.call.obj
        object.is_a?(Crystal::Call) && Fix.of(object, site.context, @receiver) == fix
      end
    end
  end
end
