module Heucristic
  module Check
    enum LintSeverity
      Error
      Warning
      Information

      def self.from_ameba(raw : String?) : LintSeverity?
        case raw
        when "Error"      then Error
        when "Warning"    then Warning
        when "Convention" then Information
        end
      end
    end
  end
end
