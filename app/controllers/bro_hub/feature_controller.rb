module BroHub
  # The base of every feature's controllers. Names the feature, which puts its pages in its sidebar section and
  # refuses (403) anyone the feature's config doesn't let in:
  #
  #   class BroHub::Safe::SessionsController < BroHub::FeatureController
  #     bro_hub_feature :safe
  class FeatureController < ApplicationController
    before_action :bro_hub_authorize_feature

    class << self
      def bro_hub_feature(key)
        bro_hub_section key
      end
    end

    private
      def bro_hub_authorize_feature
        raise BroHub::Forbidden unless BroHub.config.public_send(bro_hub_section_key).allows_any?(bro_hub_user)
      end
  end
end
