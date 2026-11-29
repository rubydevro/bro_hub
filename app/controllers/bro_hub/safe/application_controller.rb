module BroHub::Safe
  # Signing in, SSL, no-store, the schema check and who may review (BroHub.config.safe.can_audit) are
  # BroHub::FeatureController's.
  class ApplicationController < BroHub::FeatureController
    bro_hub_feature :safe

    helper_method :safe_user_label

    private
      # Who is reviewing, as stored on reviews and compared against session usernames.
      def safe_user_label
        BroHub.config.user_label.call(bro_hub_user).to_s if bro_hub_user
      end
  end
end
