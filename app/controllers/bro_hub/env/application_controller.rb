module BroHub
  module Env
    class ApplicationController < BroHub::FeatureController
      bro_hub_feature :env

      before_action { @environment = Environment.current }

      helper_method :env_can?

      private
        # permission: :create, :update, :destroy, :review or :reveal (higher ones include
        # lower ones), or :propose for "any of create, update, destroy".
        def env_can?(permission)
          BroHub.config.env.allows?(bro_hub_user, permission)
        end

        def env_authorize!(permission)
          raise BroHub::Forbidden unless env_can?(permission)
        end

        # The server needs this environment's key to do anything with the file.
        def env_require_ready
          render "bro_hub/env/shared/not_ready", status: :service_unavailable unless @environment.ready?
        end
    end
  end
end
