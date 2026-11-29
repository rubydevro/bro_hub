module BroHub
  module Cache
    class ApplicationController < BroHub::FeatureController
      bro_hub_feature :cache

      helper_method :cache_current_store, :cache_allows?

      rescue_from BroHub::Cache::UnknownStore, with: :cache_unknown_store
      rescue_from BroHub::Cache::UnsupportedStore, with: :cache_unsupported
      rescue_from BroHub::Cache::ReasonRequired, BroHub::Cache::InvalidPattern, with: :cache_rejected

      private
        def cache_allows?(permission)
          BroHub.config.cache.allows?(bro_hub_user, permission)
        end

        # Anyone who may use some part of the feature gets in (FeatureController); each action then checks its own
        # permission.
        def authorize!(permission)
          raise BroHub::Forbidden unless cache_allows?(permission)
        end

        # The store the page is about: ?store=Name, or the first configured one.
        def cache_current_store
          @cache_current_store ||= BroHub::Cache.store(params[:store])
        end

        # The typed reason, or nil. Raises when the action needs one and there is none.
        def reason_for(action)
          reason = params[:reason].to_s.strip.presence
          raise BroHub::Cache::ReasonRequired, "Say why. #{action.to_s.capitalize} needs a reason." if reason.nil? && BroHub.config.cache.reason_required?(action)

          reason
        end

        def cache_unknown_store
          head :not_found
        end

        def cache_unsupported(error)
          @unsupported = error.message
          render "bro_hub/cache/shared/unsupported", status: :unprocessable_entity
        end

        def cache_rejected(error)
          redirect_back fallback_location: cache_root_path(store: params[:store]), alert: error.message
        end

        # A SCAN cursor is a number. Anything else starts over.
        def cursor_param
          params[:cursor].to_s.match?(/\A\d+\z/) ? params[:cursor].to_s : "0"
        end
    end
  end
end
