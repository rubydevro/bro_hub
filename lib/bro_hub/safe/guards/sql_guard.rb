module BroHub::Safe
  module Guards
    # Every statement ActiveRecord runs goes through the adapter's #log. A command that
    # mentions one of BroHub's tables (to read, change or delete the audit trail) is stopped here.
    module SqlGuard
      # The console tables and the audit table every feature shares.
      TABLES = /bro_hub_/i

      # Prepends the statement check, and protects the adapter's raw driver connection (which runs SQL without #log)
      # while locked. Both are defined on AbstractAdapter itself (with_raw_connection privately).
      def self.install
        ActiveRecord::ConnectionAdapters::AbstractAdapter.prepend(self)
        Guarded.install(ActiveRecord::ConnectionAdapters::AbstractAdapter, %i[raw_connection with_raw_connection], :credentials)
      end

      private
        def log(sql, *args, **kwargs, &block)
          if BroHub::Safe.executor.executing_user_command? && sql.to_s.match?(TABLES)
            BroHub::Safe.stop!(TamperingAttempt.new("The audit trail can't be touched from the console."))
          end

          super
        end
    end
  end
end
