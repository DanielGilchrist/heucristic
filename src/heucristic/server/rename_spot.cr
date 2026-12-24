require "lsprotocol"
require "../syntax/written_name"
require "./rename"

module Heucristic
  module Server
    record RenameSpot, location : LSProtocol::Location, form : Form do
      enum Form
        Local
        Plain
        Bare
        Parameter
        Declaration
        Query
        InstanceVar
        ClassVar
        Constant
        Member
        Predicate
        Symbol

        def self.of_variable(name : String) : Form
          name.starts_with?("@@") ? ClassVar : InstanceVar
        end

        def written(name : String) : String
          case self
          in .local?, .plain?, .constant?       then name
          in .bare?, .parameter?, .declaration? then bare(name)
          in .query?                            then "#{bare(name)}?"
          in .instance_var?                     then "@#{bare(name)}"
          in .class_var?                        then "@@#{bare(name)}"
          in .member?                           then member(name)
          in .predicate?                        then "#{member(name).underscore}?"
          in .symbol?                           then member(name).underscore
          end
        end

        def valid?(written : String) : Bool
          case self
          in .local?, .parameter? then Syntax::WrittenName.local?(written)
          in .plain?
            Rename::METHOD_NAME.matches?(written) && Syntax::WrittenName.callable?(written)
          in .query?, .predicate?            then Rename::METHOD_NAME.matches?(written)
          in .bare?, .symbol?, .declaration? then Rename::BARE_NAME.matches?(written)
          in .instance_var?, .class_var?     then Rename::VARIABLE_NAME.matches?(written)
          in .constant?, .member?            then Rename::TYPE_NAME.matches?(written)
          end
        end

        def method? : Bool
          plain? || bare? || query?
        end

        private def bare(name : String) : String
          name.lstrip('@').rchop('=').rchop('?')
        end

        private def member(name : String) : String
          plain = name.rchop('?')
          plain[0]?.try(&.lowercase?) ? plain.camelcase : plain
        end
      end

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
    end
  end
end
