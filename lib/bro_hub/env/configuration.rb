module BroHub
  module Env
    # BroHub.config.env. Placeholder with the one permission that opens the section; the port adds the rest.
    class Configuration
      # ->(user) { true } lets this person into the env section.
      attr_accessor :can_review

      def initialize
        @can_review = ->(_user) { false }
      end

      # May this person see the section at all.
      def allows_any?(user)
        return false unless user

        !!can_review.call(user)
      end

      # Who may see this feature's rows in the hub's audit log.
      def audit_visible?(user)
        allows_any?(user)
      end
    end
  end
end
