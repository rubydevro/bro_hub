require "ipaddr"

module BroHub::Safe
  # Entry point for a console (or runner) process: installs the protections once, then
  # identifies the person, asks why, and opens a session.
  class Supervisor
    def run_console
      install
      start
    end

    def run_runner
      start(source: "runner", reason: runner_reason, username: runner_username, interactive: false)
      BroHub::Safe.recorder.record_command(runner_statements)
    end

    def install
      return if @installed

      # Loaded ahead of time: without this, the first command in a real console raised
      # "uninitialized constant ActiveRecord::QueryMethods::Relation" (console1984 hit the same).
      require "active_record/relation"
      BroHub::Safe.shield.install
      BroHub::Safe.lock_down! if BroHub::Safe.config.freeze_internals
      @installed = true
    end

    # Fails closed: without the console tables nothing could be recorded, so no session starts.
    def start(source: "console", reason: nil, username: nil, interactive: true)
      raise SchemaMissing unless BroHub::Schema.ready?

      BroHub::Safe.shield.lock(silent: true)
      Terminal.say(BroHub::Safe.config.welcome_message, :yellow) if interactive
      username ||= current_username
      reason ||= session_reason(username)
      BroHub::Safe.recorder.start_session(username: username, reason: reason, source: source, client_ip: current_client_ip,
                                          ssh_key_fingerprint: current_ssh_key_fingerprint)
      at_exit { stop }
    end

    def stop
      BroHub::Safe.recorder.finish_session
    end

    def current_username
      BroHub::Safe.config.username_resolver.call.to_s.strip.presence ||
        (BroHub::Safe.config.ask_for_username_if_empty && Terminal.interactive? && Terminal.ask("Please, enter your name:")) ||
        raise(MissingUsername)
    end

    # nil when unknown or not an IP address, so a bad value can't put junk into the audit trail.
    def current_client_ip
      ip = BroHub::Safe.config.client_ip_resolver&.call.to_s.strip
      IPAddr.new(ip).to_s if ip.present?
    rescue IPAddr::Error
      nil
    end

    # What `ssh-keygen -l` prints for a key: "SHA256:" and 43 base64 characters, or "MD5:" and 16 hex pairs.
    SSH_KEY_FINGERPRINT = %r{\A(SHA256:[A-Za-z0-9+/]{43}=?|MD5(:\h\h){16})\z}

    # nil when unknown or not a fingerprint, for the same reason as current_client_ip.
    def current_ssh_key_fingerprint
      fingerprint = BroHub::Safe.config.ssh_key_fingerprint_resolver&.call.to_s.strip
      fingerprint if fingerprint.match?(SSH_KEY_FINGERPRINT)
    end

    private
      # CONSOLE_REASON answers without a terminal; otherwise ask, and refuse to continue without one.
      def session_reason(username)
        env_reason = ENV["CONSOLE_REASON"].to_s.squish.first(255).presence
        return env_reason if env_reason
        raise MissingReason unless Terminal.interactive?

        Terminal.ask("#{username}, why are you using this console today?")
      end

      # Runners are usually automation: don't refuse, but record that nobody said who or why.
      def runner_reason
        ENV["CONSOLE_REASON"].to_s.squish.first(255).presence || "(no reason given)"
      end

      def runner_username
        BroHub::Safe.config.username_resolver.call.to_s.strip.presence || "(unattributed)"
      end

      def runner_statements
        "rails runner #{ARGV.join(' ')}".strip
      end
  end
end
