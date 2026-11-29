module BroHub::Apm
  # What the dead_bro gem is doing inside this process, read from its in-memory state. This is the half of
  # the status page DeadBro itself can't know: whether the gem is on, sending and healthy *here*.
  #
  # Every read is guarded: the page must keep rendering against a dead_bro version that lacks one of these.
  module LocalStatus
    module_function

    def snapshot
      config = ::DeadBro.configuration

      {
        gem_version: ::DeadBro::VERSION,
        enabled: read { config.enabled },
        api_key_set: read { config.api_key.present? },
        environment: read { ::DeadBro.env },
        endpoint: BroHub.config.apm.base_url,
        sending_paused_until: read { config.skip_until if config.skip_tracking? },
        settings_received_at: read { config.settings_received_at },
        last_heartbeat_at: read { config.last_heartbeat_at },
        sample_rate: read { config.sample_rate },
        monitor_enabled: read { config.monitor_enabled },
        explain_active: read { config.explain_active? },
        circuit_breaker: circuit_breaker,
        dropped_payloads: read { ::DeadBro::Dispatcher.instance.dropped_count },
        unserializable_payloads: read { ::DeadBro.client.serialization_failures },
        deploy_revision: read { config.resolve_deploy_id }
      }
    end

    # The client keeps its breaker private; this is the one place that reaches in for it.
    def circuit_breaker
      client = ::DeadBro.client
      breaker = client.instance_variable_get(:@circuit_breaker)
      return nil unless breaker

      { state: breaker.state, failures: breaker.failure_count, last_failure_at: breaker.last_failure_time,
        last_success_at: breaker.last_success_time }
    rescue StandardError
      nil
    end

    def read
      yield
    rescue StandardError
      nil
    end
  end
end
