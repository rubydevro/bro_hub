module BroHub::Cache
  # Records who did what, through BroHub's audit table. Keys and patterns are recorded, never values.
  module Audit
    module_function

    # target: the key, or the pattern. count: how many keys the action touched.
    def record(event, user:, store:, target: nil, count: nil, reason: nil, **details)
      BroHub::Audit.record(
        source: BroHub::Cache::AuditEvent::SOURCE, model: BroHub::Cache::AuditEvent, event: event,
        user: user,
        context: store, target: target, count: count, reason: reason, **details
      )
    end
  end
end
