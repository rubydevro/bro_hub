BroHub::Engine.routes.draw do
  root "home#index"

  # Before the features, so none can ever shadow them.
  get "audit", to: "audit_events#index", as: :audit
  get "audit/:id", to: "audit_events#show", as: :audit_event

  # Every enabled feature lives under the hub: /<mount>/<key>/..., drawn from config/routes/<key>.rb.
  # A feature that is off has no routes at all.
  BroHub::FEATURES.each_key do |key|
    next unless BroHub.feature?(key)

    scope key.to_s, module: key.to_s, as: key.to_s do
      draw key
    end
  end
end
