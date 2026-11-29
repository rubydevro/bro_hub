module BroHub
  module Apm
    # BroHub.config.apm. Placeholder with the one permission that opens the section; the port adds the rest.
    class Configuration
      # ->(user) { true } lets this person into the apm section.
      attr_accessor :can_view

      def initialize
        @can_view = ->(_user) { false }
      end

      # May this person see the section at all.
      def allows_any?(user)
        return false unless user

        !!can_view.call(user)
      end

      # It keeps no audit trail: nothing of it shows in the hub's audit log.
      def audit_visible?(_user)
        false
      end
    end
  end
end
