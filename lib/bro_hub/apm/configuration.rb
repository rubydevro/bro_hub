module BroHub
  module Apm
    # BroHub.config.apm. Nothing here touches ::DeadBro except inside methods: this class loads (via app/) even
    # when the feature is off and the dead_bro gem is absent.
    class Configuration
      # ->(user) { true/false }. Who may see DeadBro's data here. Nobody until you say so: the pages show
      # SQL statements, exception messages and request paths.
      attr_accessor :can_view

      # Both default to what the dead_bro gem already uses, so there is normally nothing to set.
      attr_writer :api_key, :base_url

      # Seconds a DeadBro response is kept in Rails.cache, so browsing the hub doesn't hit DeadBro on
      # every click. 0 turns caching off.
      attr_accessor :cache_ttl

      attr_accessor :open_timeout, :read_timeout

      def initialize
        @can_view = ->(_user) { false }
        @cache_ttl = 30
        @open_timeout = 2
        @read_timeout = 5
      end

      def allows?(user)
        !user.nil? && !!can_view.call(user)
      end

      # May this person see the section at all.
      def allows_any?(user)
        allows?(user)
      end

      # It keeps no audit trail: nothing of it shows in the hub's audit log.
      def audit_visible?(_user)
        false
      end

      def api_key
        (@api_key.presence || ::DeadBro.configuration.api_key).to_s.presence
      end

      # Same endpoint selection as the dead_bro client uses to send metrics.
      def base_url
        return @base_url.to_s.chomp("/") if @base_url.present?

        if ::DeadBro.configuration.ruby_dev
          "http://localhost:3100"
        elsif ENV["USE_STAGING_ENDPOINT"].present?
          "https://deadbro.aberatii.com"
        else
          "https://www.deadbro.com"
        end
      end
    end
  end
end
