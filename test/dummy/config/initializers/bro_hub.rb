BroHub.configure do |config|
  # BRO_HUB_FEATURES=safe,env picks the features; the default is every one but :apm, which needs the dead_bro gem
  # and that isn't in the bundle yet.
  config.features =
    if ENV["BRO_HUB_FEATURES"].present?
      ENV["BRO_HUB_FEATURES"].split(",").map(&:strip)
    else
      %i[safe env cache]
    end

  config.safe.can_audit = ->(user) { user.can?(:audit) }
  # The dummy app runs in development/test, so the console protections are switched on explicitly where wanted
  # (the e2e tests boot a real console with BRO_HUB_SAFE_E2E=1).
  config.safe.protected_environments = %w[ production development ]
  config.safe.freeze_internals = ENV["BRO_HUB_SAFE_E2E_FREEZE"].present?
  config.safe.enabled = true if ENV["BRO_HUB_SAFE_E2E"]
  config.safe.audit_runner = true if ENV["BRO_HUB_SAFE_E2E_RUNNER"]
  # EnvBro manages the running environment's credentials (test/dummy/config/credentials/test.yml.enc in tests).
  config.env.can_create = ->(user) { user.can?(:create) }
  config.env.can_update = ->(user) { user.can?(:update) }
  config.env.can_destroy = ->(user) { user.can?(:destroy) }
  config.env.can_review = ->(user) { user.can?(:review) }
  config.env.can_reveal = ->(user) { user.can?(:reveal) }
  # CacheBro: the permission names are prefixed so the roles don't collide with the other features' roles.
  config.cache.can_view_keys = ->(user) { user.can?(:cache_view_keys) }
  config.cache.can_view_values = ->(user) { user.can?(:cache_view_values) }
  config.cache.can_delete = ->(user) { user.can?(:cache_delete) }
  config.cache.can_purge = ->(user) { user.can?(:cache_purge) }
  config.cache.can_flush = ->(user) { user.can?(:cache_flush) }
  config.cache.can_audit = ->(user) { user.can?(:cache_audit) }
  config.apm.can_view = ->(user) { user.can?(:apm) }
end
