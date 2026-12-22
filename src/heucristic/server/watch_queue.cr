require "lsprotocol"

module Heucristic
  module Server
    class WatchQueue
      record Loading, queued : Array(LSProtocol::FileEvent)
      record Ready

      alias State = Loading | Ready

      @state : State

      def initialize : Nil
        @state = Loading.new(Array(LSProtocol::FileEvent).new)
      end

      def admit(changes : Array(LSProtocol::FileEvent)) : Array(LSProtocol::FileEvent)
        state = @state
        case state
        in Loading
          state.queued.concat(changes)
          Array(LSProtocol::FileEvent).new
        in Ready then changes
        end
      end

      def release : Array(LSProtocol::FileEvent)
        state = @state
        case state
        in Loading
          @state = Ready.new
          state.queued
        in Ready then Array(LSProtocol::FileEvent).new
        end
      end
    end
  end
end
