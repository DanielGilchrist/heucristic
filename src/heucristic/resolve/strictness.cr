require "../index/restriction"
require "../syntax/type"

module Heucristic
  module Resolve
    enum Strictness
      Unrestricted
      Underscore
      Written

      def self.of(restriction : Index::Restriction) : Strictness
        case restriction
        in Index::Unrestricted                           then Unrestricted
        in Syntax::Underscore                            then Underscore
        in Syntax::TypeReader::Unsupported, Syntax::Type then Written
        end
      end
    end
  end
end
