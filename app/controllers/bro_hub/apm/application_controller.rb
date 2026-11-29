module BroHub
  module Apm
    class ApplicationController < BroHub::FeatureController
      bro_hub_feature :apm

      private
        def apm_api
          BroHub::Apm.api
        end

        # Runs the block (a call to DeadBro) and returns its data. When DeadBro can't answer, @error is set
        # and the page renders a notice instead of failing: the hub must not 500 because DeadBro is down.
        def apm_fetch
          yield
        rescue BroHub::Apm::Api::Error => error
          @error = error
          nil
        end

        # Only these reach DeadBro; everything else in the query string is dropped.
        def apm_params(*keys)
          params.permit(*keys).to_h.symbolize_keys
        end
    end
  end
end
