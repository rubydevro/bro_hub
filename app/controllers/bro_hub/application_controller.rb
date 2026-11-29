module BroHub
  class ApplicationController < BroHub.config.parent_controller.constantize
    include BroHub::ControllerBase

    # First: before the host's or the hub's authorization, which would query tables that may not exist yet.
    before_action :bro_hub_require_schema
    before_action :bro_hub_require_ssl
    before_action :bro_hub_no_store

    private
      def bro_hub_require_schema
        return if BroHub::Schema.ready?

        bro_hub_no_store
        @missing = BroHub::Schema.missing
        render "bro_hub/shared/schema_missing", layout: false, status: :service_unavailable
      end

      def bro_hub_require_ssl
        head :forbidden if BroHub.config.require_ssl && !request.ssl?
      end

      def bro_hub_no_store
        response.headers["Cache-Control"] = "no-store"
        response.headers["Pragma"] = "no-cache"
      end
  end
end
