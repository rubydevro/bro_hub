module BroHub::Safe
  # Writes the audit trail. Everything here runs as the system (never as a user command),
  # and silences SQL logging so the trail doesn't spill into the console.
  class Recorder
    attr_reader :session, :unlock

    def start_session(username:, reason:, source: "console", client_ip: nil, ssh_key_fingerprint: nil)
      quietly do
        @session = Session.create!(
          username: username, reason: reason, source: source, client_ip: client_ip, ssh_key_fingerprint: ssh_key_fingerprint,
          hostname: Socket.gethostname, pid: Process.pid, started_at: Time.current
        )
        Trail.record(:session_started, session: @session, reason: reason, via: source, **{ ssh_key: ssh_key_fingerprint }.compact)
      end
      BroHub::Safe.notify(:session_started, session: @session)
      @session
    end

    def finish_session
      return unless @session

      quietly do
        end_unlock
        @session.update!(ended_at: Time.current)
      end
      @session = nil
    end

    # resources: array of symbols, e.g. [:all] or [:credentials]
    def start_unlock(resources, justification)
      quietly do
        end_unlock
        @unlock = session.unlocks.create!(
          resources: resources.join(","), justification: justification, started_at: Time.current
        )
        Trail.record(:sensitive_unlocked, session: session, reason: justification, resources: resources.map(&:to_s))
      end
      BroHub::Safe.notify(:unlocked, session: session, unlock: @unlock)
      @unlock
    end

    def end_unlock
      return unless @unlock

      quietly { @unlock.update!(ended_at: Time.current) }
      @unlock = nil
    end

    # Records a command before it runs, linked to the current unlock window if any.
    def record_command(statements)
      quietly do
        session.commands.create!(statements: Array(statements).join("\n").strip, unlock: unlock)
      end
    end

    def flag(command, status, reason)
      quietly do
        command.update!(status: status, flag_reason: reason)
        Trail.record(:command_flagged, session: session, reason: reason, status: status.to_s, command_id: command.id)
      end
      BroHub::Safe.notify(:command_flagged, session: session, command: command, status: status, reason: reason)
      command
    end

    private
      def quietly(&block)
        BroHub::Safe.executor.run_as_system do
          if BroHub::Safe.debug
            ensure_connected(&block)
          else
            ActiveRecord::Base.logger.silence { ensure_connected(&block) }
          end
        end
      end

      def ensure_connected
        connection = Session.connection
        connection.reconnect! unless connection.active?
        yield
      end
  end
end
