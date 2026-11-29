module BroHub::Safe
  module Guards
    # ENV holds secrets in most deployments. Reading a protected variable by name raises; dumping
    # the whole thing returns it with the protected values filtered.
    module EnvGuard
      FILTERED = "[FILTERED]".freeze
      # delete returns the value it removed.
      KEYED = %i[ [] fetch delete ].freeze
      MULTI = %i[ values_at fetch_values slice ].freeze
      DUMPS = %i[ to_h to_hash to_a each each_pair each_value select filter reject filter_map values key assoc rassoc invert
                   except ].freeze
      # Shown whenever the console prints a value, not only when typed directly. IRB prints with pretty_print.
      DISPLAY = %i[ inspect pretty_print ].freeze
      # ENV's own C methods that hand every value to a block (or swap them all out) without going through #each.
      # Typed at the console while locked they raise: there is nothing to filter them to.
      ITERATING = %i[ shift delete_if keep_if select! filter! reject! replace ].freeze
      # Hand the old value to the block when one is given.
      WITH_BLOCK = %i[ update merge! ].freeze

      def self.redacted
        ENV.to_h.to_h { |name, value| [ name, BroHub::Safe.config.protected_env_name?(name) ? FILTERED : value ] }
      end

      def self.guard_name!(name, caller_locations)
        return unless BroHub::Safe.config.protected_env_name?(name)

        BroHub::Safe.guard!(:env, "(#{name})", locations: caller_locations)
      end

      module Guard
        EnvGuard::KEYED.each do |method_name|
          define_method(method_name) do |name, *args, **kwargs, &block|
            EnvGuard.guard_name!(name, caller_locations(1, 1)) if BroHub::Safe.executor.executing_user_command?
            super(name, *args, **kwargs, &block)
          end
        end

        EnvGuard::MULTI.each do |method_name|
          define_method(method_name) do |*names, **kwargs, &block|
            if BroHub::Safe.executor.executing_user_command?
              locations = caller_locations(1, 1)
              names.flatten.each { |name| EnvGuard.guard_name!(name, locations) }
            end
            super(*names, **kwargs, &block)
          end
        end

        EnvGuard::DUMPS.each do |method_name|
          define_method(method_name) do |*args, **kwargs, &block|
            if BroHub::Safe.executor.executing_user_command? && BroHub::Safe.executor.from_console?(caller_locations(1, 1)) && BroHub::Safe.shield.protects?(:env)
              EnvGuard.redacted.public_send(method_name, *args, **kwargs, &block)
            else
              super(*args, **kwargs, &block)
            end
          end
        end

        EnvGuard::ITERATING.each do |method_name|
          define_method(method_name) do |*args, **kwargs, &block|
            BroHub::Safe.guard!(:env, "(#{method_name})", locations: caller_locations(1, 1)) if BroHub::Safe.executor.executing_user_command?
            super(*args, **kwargs, &block)
          end
        end

        EnvGuard::WITH_BLOCK.each do |method_name|
          define_method(method_name) do |*args, **kwargs, &block|
            if block && BroHub::Safe.executor.executing_user_command?
              BroHub::Safe.guard!(:env, "(#{method_name} with a block)", locations: caller_locations(1, 1))
            end
            super(*args, **kwargs, &block)
          end
        end

        EnvGuard::DISPLAY.each do |method_name|
          define_method(method_name) do |*args, **kwargs, &block|
            if BroHub::Safe.executor.executing_user_command? && BroHub::Safe.shield.protects?(:env)
              EnvGuard.redacted.public_send(method_name, *args, **kwargs, &block)
            else
              super(*args, **kwargs, &block)
            end
          end
        end
      end

      def self.install
        ENV.singleton_class.prepend(Guard)
      end
    end
  end
end
