module BroHub
  # The opt-in features, in the order the keys are listed in error messages. Sidebar items live with each
  # feature's own namespace, not here.
  FEATURES = {
    safe: { namespace: "BroHub::Safe", label: "SafeBro · audit", accent: :red, order: 10 },
    env: { namespace: "BroHub::Env", label: "EnvBro · config", accent: :green, order: 20 },
    apm: { namespace: "BroHub::Apm", label: "DeadBro · performance", accent: :violet, order: 30 },
    cache: { namespace: "BroHub::Cache", label: "CacheBro · cache", accent: :blue, order: 40 }
  }.freeze

  # Raised at boot when an enabled feature needs a gem the host app doesn't have.
  class MissingDependency < StandardError; end
end
