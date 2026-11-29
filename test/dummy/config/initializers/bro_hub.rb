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
  config.env.can_review = ->(user) { user.can?(:review) }
  config.cache.can_view_keys = ->(user) { user.can?(:cache) }
  config.apm.can_view = ->(user) { user.can?(:apm) }
end
