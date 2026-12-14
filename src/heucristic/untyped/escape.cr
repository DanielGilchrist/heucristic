module Heucristic
  module Untyped
    module Escape
      extend self

      def message(text : String) : String
        text.gsub('%', "%25").gsub('\r', "%0D").gsub('\n', "%0A")
      end

      def field(text : String) : String
        message(text).gsub(':', "%3A").gsub(',', "%2C")
      end
    end
  end
end
