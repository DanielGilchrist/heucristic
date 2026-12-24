require "lsprotocol"

module Heucristic
  module Server
    record RenameSpot, location : LSProtocol::Location, form : Form do
      def self.range_at(
        spots : Array(RenameSpot),
        position : LSProtocol::Position,
      ) : LSProtocol::Range?
        spots.each do |spot|
          range = spot.location.range
          next unless range.start.line == position.line

          return range if range.start.character <= position.character <= range.end.character
        end
        nil
      end

      enum Form
        Plain
        Setter
        Argument
        InstanceVar
        ClassVar
        Constant

        def self.of_variable(name : String) : Form
          name.starts_with?("@@") ? ClassVar : InstanceVar
        end

        def written(name : String) : String
          case self
          in .plain?, .constant? then name
          in .setter?            then name.rchop('=')
          in .argument?          then name.lstrip('@')
          in .instance_var?      then "@#{name.lstrip('@')}"
          in .class_var?         then "@@#{name.lstrip('@')}"
          end
        end

        def valid?(written : String) : Bool
          case self
          in .plain?                     then Rename::METHOD_NAME.matches?(written)
          in .setter?, .argument?        then Rename::SETTER_NAME.matches?(written)
          in .instance_var?, .class_var? then Rename::VARIABLE_NAME.matches?(written)
          in .constant?                  then Rename::TYPE_NAME.matches?(written)
          end
        end
      end
    end
  end
end
