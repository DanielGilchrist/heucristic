require "../index/def"
require "../syntax/type"
require "./overload_shape"
require "./types"

module Heucristic
  module Resolve
    class OverloadOrder
      enum Rank
        Before
        Same
        After
        Apart

        def self.of(before : Bool, after : Bool) : Rank
          return after ? Same : Before if before

          after ? After : Apart
        end
      end

      private enum Verdict
        Precedes
        Follows
        Even

        def self.either(mine : Bool, theirs : Bool) : Verdict
          return Even if mine == theirs

          mine ? Precedes : Follows
        end
      end

      def initialize(@types : Types) : Nil
        @shapes = Hash(Index::Def, OverloadShape).new.compare_by_identity
      end

      def invalidate : Nil
        @shapes.clear
      end

      def sorted(entries : Array(Index::Def)) : Array(Index::Def)?
        shapes = entries.map { |entry| shape(entry) }
        return unless shapes.all?(&.settled?) && in_one_file?(entries)

        shapes.sort! { |left, right| written_before?(left.entry, right.entry) ? -1 : 1 }
        sorted = Array(OverloadShape).new(shapes.size)
        shapes.each { |shape| insert(shape, sorted) }
        sorted.map(&.entry)
      end

      def before?(entry : Index::Def, other : Index::Def) : Bool
        rank(shape(entry), shape(other)).before?
      end

      def replaces?(entry : Index::Def, earlier : Index::Def) : Bool
        return false unless entry.path == earlier.path && written_before?(earlier, entry)
        return false unless entry.name == earlier.name && entry.owner == earlier.owner
        return false unless entry.receiver == earlier.receiver

        rank(shape(entry), shape(earlier)).same?
      end

      private def shape(entry : Index::Def) : OverloadShape
        @shapes[entry] ||= build(entry)
      end

      private def build(entry : Index::Def) : OverloadShape
        types = Hash(String, Resolution).new
        settled = true
        entry.parameters.each do |parameter|
          restriction = parameter.restriction
          case restriction
          in Index::Unrestricted, Syntax::Underscore then next
          in Syntax::TypeReader::Unsupported         then settled = false
          in Syntax::Type
            type = typed(entry, restriction)
            types[parameter.name] = type
            settled &&= known?(type)
          end
        end
        OverloadShape.new(entry, types, settled)
      end

      private def known?(type : Resolution) : Bool
        case type
        in Unknown             then false
        in TypeVar, ProgramRef then true
        in MetaRef             then known?(type.of)
        in UnionRef            then type.members.all? { |member| known?(member) }
        in TypeRef             then !@types.ancestors(type.identity).is_a?(Unknown)
        end
      end

      private def rank(mine : OverloadShape, theirs : OverloadShape) : Rank
        Rank.of(precedes?(mine, theirs), precedes?(theirs, mine))
      end

      private def in_one_file?(entries : Array(Index::Def)) : Bool
        path = entries.first.path
        entries.all? do |entry|
          entry.path == path && entries.count(&.name_span.==(entry.name_span)) == 1
        end
      end

      private def written_before?(entry : Index::Def, other : Index::Def) : Bool
        entry.name_span.before?(other.name_span)
      end

      private def insert(shape : OverloadShape, sorted : Array(OverloadShape)) : Nil
        sorted.each_with_index do |existing, index|
          case rank(shape, existing)
          in .apart?, .after? then next
          in .same?
            sorted[index] = shape
            return
          in .before?
            sorted.insert(index, shape)
            return
          end
        end
        sorted << shape
      end

      private def precedes?(mine : OverloadShape, theirs : OverloadShape) : Bool
        return false unless mine.entry.yields == theirs.entry.yields

        verdict = by_size(mine, theirs)
        verdict = by_splats(mine, theirs) if verdict.even?
        verdict = by_positionals(mine, theirs) if verdict.even?
        verdict = by_stars(mine, theirs) if verdict.even?
        verdict = by_names(mine, theirs) if verdict.even?
        !verdict.follows?
      end

      private def by_size(mine : OverloadShape, theirs : OverloadShape) : Verdict
        return Verdict::Precedes if theirs.takes_at_most?(mine.least - 1)
        return Verdict::Follows if mine.takes_at_most?(theirs.least - 1)

        Verdict::Even
      end

      private def by_splats(mine : OverloadShape, theirs : OverloadShape) : Verdict
        verdict = Verdict.either(mine.options.nil?, theirs.options.nil?)
        verdict.even? ? Verdict.either(!mine.starred?, !theirs.starred?) : verdict
      end

      private def by_positionals(mine : OverloadShape, theirs : OverloadShape) : Verdict
        mine.most_with(theirs).times do |index|
          given = mine.ordered[index]?
          other = theirs.ordered[index]?
          break unless given && other

          return Verdict::Follows unless admitted?(mine, given, theirs, other)
          next if unrestricted?(given) || unrestricted?(other)
          return Verdict::Follows if given.kind.splat?
        end
        Verdict::Even
      end

      private def by_stars(mine : OverloadShape, theirs : OverloadShape) : Verdict
        return Verdict::Even unless mine.starred? && theirs.starred?
        unless mine.star_index == theirs.star_index
          return mine.star_index < theirs.star_index ? Verdict::Follows : Verdict::Precedes
        end

        by_restrictions(mine, mine.splat, theirs, theirs.splat)
      end

      private def by_names(mine : OverloadShape, theirs : OverloadShape) : Verdict
        return Verdict::Follows if mine.keyworded? != theirs.keyworded?
        return by_restrictions(mine, mine.options, theirs, theirs.options) unless mine.keyworded?

        names = mine.required_names
        others = theirs.required_names
        return Verdict::Follows unless names.map(&.external_name) == others.map(&.external_name)

        admitted = names.each_with_index.all? do |given, index|
          admitted?(mine, given, theirs, others[index])
        end
        admitted ? Verdict::Precedes : Verdict::Follows
      end

      private def by_restrictions(
        mine : OverloadShape,
        given : Index::Parameter?,
        theirs : OverloadShape,
        other : Index::Parameter?,
      ) : Verdict
        restricted = given && !unrestricted?(given) ? given : nil
        other_restricted = other && !unrestricted?(other) ? other : nil
        if restricted && other_restricted
          return Verdict::Even if admitted?(mine, restricted, theirs, other_restricted)

          return Verdict::Follows
        end
        Verdict.either(!restricted.nil?, !other_restricted.nil?)
      end

      private def unrestricted?(parameter : Index::Parameter) : Bool
        parameter.restriction.is_a?(Index::Unrestricted)
      end

      private def admitted?(
        mine : OverloadShape,
        given : Index::Parameter,
        theirs : OverloadShape,
        other : Index::Parameter,
      ) : Bool
        wide = other.restriction
        narrow = given.restriction
        return true if wide.is_a?(Index::Unrestricted) || narrow == wide
        return false if narrow.is_a?(Index::Unrestricted)
        return true if wide.is_a?(Syntax::Underscore)

        narrow_type = mine.types[given.name]?
        wide_type = theirs.types[other.name]?
        return false unless narrow_type && wide_type

        within?(narrow_type, wide_type)
      end

      private def typed(entry : Index::Def, restriction : Syntax::Type) : Resolution
        owner = entry.owner
        vars = owner.is_a?(Index::Identity) ? @types.type_vars_of(owner) : Array(String).new
        scope = Scope.new(owner, entry.free_vars + vars, Array(Binding).new, entry.path)
        @types.resolve(restriction, scope)
      end

      private def within?(narrow : Resolution, wide : Resolution) : Bool
        return false if narrow.is_a?(Unknown) || wide.is_a?(Unknown)
        return true if narrow == wide || wide.is_a?(TypeVar)

        case narrow
        in TypeVar, Unknown, ProgramRef then false
        in UnionRef                     then narrow.members.all? { |member| within?(member, wide) }
        in TypeRef, MetaRef
          return member_within?(narrow, wide) unless wide.is_a?(UnionRef)

          wide.members.any? { |member| member_within?(narrow, member) }
        end
      end

      private def member_within?(narrow : TypeRef | MetaRef, wide : Resolution) : Bool
        case wide
        in Unknown, TypeVar, ProgramRef, UnionRef then false
        in MetaRef
          narrow.is_a?(MetaRef) && within?(narrow.of, wide.of)
        in TypeRef
          return wide.is?(:class) if narrow.is_a?(MetaRef)
          return arguments_within?(narrow, wide) if narrow.identity == wide.identity

          chain = @types.ancestors(narrow.identity)
          !chain.is_a?(Unknown) && chain.includes?(wide.identity)
        end
      end

      private def arguments_within?(narrow : TypeRef, wide : TypeRef) : Bool
        return true if wide.arguments.empty?
        return false unless narrow.arguments.size == wide.arguments.size

        narrow.arguments.zip(wide.arguments).all? { |given, other| within?(given, other) }
      end
    end
  end
end
