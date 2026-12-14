require "colorize"
require "./role"

module Heucristic
  module Untyped
    enum Styling
      Plain
      Coloured

      def self.of(io : IO) : Styling
        Colorize.default_enabled?(io) ? Coloured : Plain
      end

      def paint(text : String, role : Role) : Colorize::Object(String)
        unstyled : Colorize::Object(String) = text.colorize.toggle(coloured?)
        case role
        in .heading?  then unstyled.bold
        in .count?    then unstyled.yellow
        in .location? then unstyled.cyan
        in .quiet?    then unstyled.dim
        end
      end
    end
  end
end
