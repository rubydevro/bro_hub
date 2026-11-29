module BroHub::Safe
  module Guards
    # Every statement ActiveRecord runs goes through the adapter's #log. A command that
    # mentions one of BroHub's tables (to read, change or delete the audit trail) is stopped here.
    module SqlGuard
      # The console tables and the audit table every feature shares.
      TABLES = /bro_hub_/i

      private
        def log(sql, *args, **kwargs, &block)
          if BroHub::Safe.executor.executing_user_command? && sql.to_s.match?(TABLES)
            raise TamperingAttempt, "The audit trail can't be touched from the console."
          end

          super
        end
    end
  end
end
