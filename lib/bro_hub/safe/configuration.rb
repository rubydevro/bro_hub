module BroHub
  module Safe
    # BroHub.config.safe. Placeholder with the one permission that opens the section; the port adds the rest.
    class Configuration
      # ->(user) { true } lets this person into the safe section.
      attr_accessor :can_audit

      def initialize
        @can_audit = ->(_user) { false }
      end

      # May this person see the section at all.
      def allows_any?(user)
        return false unless user

        !!can_audit.call(user)
      end

      # Who may see this feature's rows in the hub's audit log.
      def audit_visible?(user)
        allows_any?(user)
      end
    end
  end
end
