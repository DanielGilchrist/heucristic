module Heucristic
  module Server
    enum InlaySetting
      Off
      On
      Refreshed

      def shown? : Bool
        case self
        in .off?             then false
        in .on?, .refreshed? then true
        end
      end
    end
  end
end
