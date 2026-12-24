require "compiler/crystal/syntax"
require "../index/sites"
require "../index/body_traits"
require "../resolve/types"
require "../resolve/methods"
require "../resolve/returned_values"
require "../resolve/scope"
require "../syntax/type_reader"
require "../syntax/well_known"
require "./environment"
require "./inspection"
require "./finding"
require "./settled"
require "./fit"

module Heucristic
  module Check
    struct Returns
      include Inspection

      @types : Resolve::Types
      @values : Resolve::ReturnedValues
      @settled : Settled
      @fit : Fit

      def initialize(environment : Environment) : Nil
        @types = environment.types
        @values = Resolve::ReturnedValues.new(environment.receiver)
        @settled = environment.settled
        @fit = environment.fit
      end

      def run(sites : Index::Sites, findings : Array(Finding)) : Nil
        return unless @settled.program?

        sites.defs.each { |site| check(site, sites, findings) }
      end

      private def check(
        site : Syntax::Uses::DefSite,
        sites : Index::Sites,
        findings : Array(Finding),
      ) : Nil
        node = site.node
        restriction = node.return_type
        location = node.name_location
        return unless restriction && location
        return if node.abstract? || Syntax::WellKnown::Initialize.named?(node.name)
        return if Index::BodyTraits.of(node).macro_body

        read = Syntax::TypeReader.read(restriction)
        return unless read.is_a?(Syntax::Type)
        return if read.is_a?(Syntax::SelfType)

        context = site.context
        scope = Resolve::Scope.of(context)
        expected = @types.resolve_lexically(read, scope)
        return unless @fit.checkable?(expected)

        @values.of(site, sites).each do |value|
          actual = value.type
          next if actual.is_a?(Resolve::Unknown)
          next if @fit.fits?(expected, actual, Resolve::Precision.of(value.node, actual))

          span = span_for(value.node, node, sites.text)
          return unless span

          message = String.build do |io|
            io << "method " << qualified(node, context) << " must return " << expected
            io << " but it is returning " << actual
          end
          findings << Finding.new(:return_mismatch, message, span)
          return
        end
      end

      private def span_for(
        value : Crystal::ASTNode?,
        node : Crystal::Def,
        text : Document::Text,
      ) : Document::Span?
        location = value.try(&.location)
        unless value && location
          name_location = node.name_location
          return unless name_location

          return text.span_at(name_location, node.name.size)
        end

        start = Document::Point.from(location)
        finish = value.end_location
        stop = finish ? Document::Point.from(finish).advance(1) : start.advance(value.to_s.size)
        span = text.span(start, stop)
        span.is_a?(Document::Span) ? span : nil
      end

      private def qualified(node : Crystal::Def, context : Syntax::Context) : String
        owner = context.owner
        return "::#{node.name}" if owner.is_a?(Index::TopLevel)

        "#{owner}#{node.receiver ? "." : "#"}#{node.name}"
      end
    end
  end
end
