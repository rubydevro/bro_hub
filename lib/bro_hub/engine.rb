module BroHub
  class Engine < ::Rails::Engine
    isolate_namespace BroHub

    class << self
      # Fails fast at boot, with an instruction, when an enabled feature's gem is missing.
      def check_dependencies!(features)
        return unless features.include?(:apm)

        begin
          require_dead_bro
        rescue LoadError
          raise BroHub::MissingDependency,
            %(BroHub's apm feature needs the dead_bro gem. Add gem "dead_bro" to your Gemfile, or remove :apm from config.features.)
        end
      end

      def require_dead_bro
        require "dead_bro"
      end
    end

    # After the host's config/initializers, so config.features is already set.
    initializer "bro_hub.features", after: :load_config_initializers do
      BroHub::Engine.check_dependencies!(BroHub.config.features)
    end

    # One sidebar section per enabled feature.
    initializer "bro_hub.sections", after: "bro_hub.features" do
      BroHub.register_feature_sections!
    end
  end
end
