module BroHub::Safe
  # Signing in, SSL, no-store, the schema check and who may review (BroHub.config.safe.can_audit) are
  # BroHub::FeatureController's.
  class ApplicationController < BroHub::FeatureController
    bro_hub_feature :safe

    helper_method :safe_user_label

    private
      # Who is reviewing, as stored on reviews.
      def safe_user_label
        BroHub.config.user_label.call(bro_hub_user).to_s if bro_hub_user
      end

      # May the signed-in user review this session? Not when it's their own (by the name they use at the console),
      # unless config.safe.allow_self_audit.
      def safe_can_review?(session)
        return true if BroHub.config.safe.allow_self_audit

        console_name = BroHub.config.safe.console_username.call(bro_hub_user).to_s if bro_hub_user
        console_name.blank? || console_name != session.username
      end
  end
end
