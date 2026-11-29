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
  # EnvBro manages the running environment's credentials (test/dummy/config/credentials/test.yml.enc in tests).
  config.env.can_create = ->(user) { user.can?(:create) }
  config.env.can_update = ->(user) { user.can?(:update) }
  config.env.can_destroy = ->(user) { user.can?(:destroy) }
  config.env.can_review = ->(user) { user.can?(:review) }
  config.env.can_reveal = ->(user) { user.can?(:reveal) }
  config.cache.can_view_keys = ->(user) { user.can?(:cache) }
  config.apm.can_view = ->(user) { user.can?(:apm) }
end
