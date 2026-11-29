module BroHub::Safe
  module Guards
    # Constants can be built from strings (Object.const_get("Bro" + "Hub"), "BroHub".constantize),
    # which the validator can't see. Resolve them through the validator when asked from the console.
    module ConstGuard
      module Lookup
        def const_get(name, *args)
          ConstGuard.check!(name, caller_locations(1, 1)) if BroHub::Safe.executor.executing_user_command?
          super
        end
      end

      module StringLookup
        def constantize
          ConstGuard.check!(self, caller_locations(1, 1)) if BroHub::Safe.executor.executing_user_command?
          super
        end

        def safe_constantize
          ConstGuard.check!(self, caller_locations(1, 1)) if BroHub::Safe.executor.executing_user_command?
          super
        end
      end

      def self.check!(name, locations)
        return unless BroHub::Safe.executor.from_console?(locations)

        BroHub::Safe.executor.run_as_system { BroHub::Safe.validator.validate(name.to_s, locked: BroHub::Safe.shield.locked?) }
      rescue SuspiciousCommand => suspicion
        # e.g. Object.const_get("EN" + "V"): the name the command never spelled out is flagged, and it still runs.
        BroHub::Safe.executor.report_suspicion(suspicion.message)
      rescue ForbiddenCommand => error
        BroHub::Safe.stop!(error)
      end

      def self.install
        Module.prepend(Lookup)
        String.prepend(StringLookup)
      end
    end
  end
end
