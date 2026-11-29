module BroHub
  class Engine < ::Rails::Engine
    isolate_namespace BroHub

    class << self
      # Fails fast at boot, with an instruction, when an enabled feature's gem is missing.
      def check_dependencies!(features)
        return unless features.include?(:apm)

        begin
          require_dead_bro
        rescue LoadError => error
          # Only the gem itself being absent is a missing dependency. A LoadError raised inside an installed
          # dead_bro is a real bug and must not be disguised.
          raise unless error.path == "dead_bro"

          raise BroHub::MissingDependency,
            %(BroHub's apm feature needs the dead_bro gem. Add gem "dead_bro" to your Gemfile, or remove :apm from config.features.)
        end

        # These reference ::DeadBro, so they load only once the gem is known to be there.
        require "bro_hub/apm/api"
        require "bro_hub/apm/local_status"
      end

      def require_dead_bro
        require "dead_bro"
      end
    end

    # After the host's config/initializers, so config.features is already set.
    initializer "bro_hub.features", after: :load_config_initializers do
      BroHub::Engine.check_dependencies!(BroHub.config.features)
    end

    # Secret values and uploaded files must never end up in the host's logs. The names are specific to EnvBro's forms.
    initializer "bro_hub.filter_parameters" do |app|
      app.config.filter_parameters += %i[secret_value proposed_file base_file proposed_enc base_enc]
    end

    # The reason people type for a cache action is never worth logging. After the host's initializers, so
    # config.features is already set.
    initializer "bro_hub.cache_filter_parameters", after: "bro_hub.features" do |app|
      app.config.filter_parameters += %i[reason] if BroHub.feature?(:cache)
    end

    # Credentials are read at boot, so this is when a merged proposal takes effect.
    config.after_initialize do
      BroHub::Env::Deployments.track if BroHub.feature?(:env)
    end

    # The safe feature: nothing is installed by merely loading the gem. Its protections start with the console.
    console do
      BroHub::Safe.supervisor.run_console if BroHub.feature?(:safe) && BroHub.config.safe.enabled?
    end

    runner do
      BroHub::Safe.supervisor.run_runner if BroHub.feature?(:safe) && BroHub.config.safe.enabled? && BroHub.config.safe.audit_runner
    end

    # One sidebar section per enabled feature.
    initializer "bro_hub.sections", after: "bro_hub.features" do
      BroHub.register_feature_sections!
    end
  end
end
