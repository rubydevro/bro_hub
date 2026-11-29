require "bro_hub/version"
require "bro_hub/features"
require "bro_hub/configuration"
require "bro_hub/section"
require "bro_hub/registry"
require "bro_hub/layout"
require "bro_hub/controller_base"
require "bro_hub/audit"
require "bro_hub/schema"
require "bro_hub/safe"
require "bro_hub/env"
require "bro_hub/apm"
require "bro_hub/cache"
require "bro_hub/engine"

# One admin dashboard with opt-in features (see BroHub::FEATURES):
#
#   BroHub.configure { |config| config.features = %i[safe env] }
#
# Each enabled feature lives under <mount>/<key> and gets a sidebar section.
module BroHub
  # Raised by a feature's controller when this person may not use the feature. Answered with a 403.
  class Forbidden < StandardError; end

  SKULL_PATH = File.expand_path("bro_hub/skull.png", __dir__)
  STYLES_PATH = File.expand_path("bro_hub/styles.css", __dir__)

  class << self
    def config
      @config ||= Configuration.new
    end

    def configure
      yield config
    end

    def feature?(key)
      config.features.include?(key.to_s.to_sym)
    end

    def registry
      @registry ||= Registry.new
    end

    # Adds (or replaces) a section in the sidebar. See Section for the options.
    def register(key, **options)
      registry.register(Section.new(key, **options))
    end

    # The sidebar: one section per enabled feature, rebuilt from scratch. Run at boot and by Testing.with_features.
    def register_feature_sections!
      registry.clear
      FEATURES.each do |key, feature|
        next unless feature?(key)

        register key, label: feature[:label], accent: feature[:accent], order: feature[:order],
          items: feature[:namespace].constantize::SIDEBAR_ITEMS,
          visible_to: ->(user) { config.public_send(key).allows_any?(user) },
          audit_visible_to: ->(user) { config.public_send(key).audit_visible?(user) }
      end
      registry
    end

    def skull_data_uri
      @skull_data_uri ||= "data:image/png;base64,#{[ File.binread(SKULL_PATH) ].pack("m0")}"
    end

    def styles
      @styles ||= File.read(STYLES_PATH)
    end
  end
end
