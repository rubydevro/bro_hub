require "bro_hub/cache/errors"
require "bro_hub/cache/configuration"
require "bro_hub/cache/redis_store"
require "bro_hub/cache/audit"

module BroHub
  # The cache feature (was CacheBro): browse, inspect and purge a Rails Redis cache.
  #
  # * Search keys (TTL, size), reveal a value, delete a key, purge a pattern, flush a namespace.
  # * Permissions are lambdas (BroHub.config.cache). Revealing values is its own permission.
  # * Everything that reveals or deletes is recorded, append-only, with who, what, how many and (optionally) why.
  #
  # This is a convenience for people who already have a console, not a sandbox: it makes the same actions easier
  # to do and impossible to do unrecorded through the UI.
  module Cache
    # The sidebar items of this feature's section, relative to <mount>/cache. Showing an item is navigation only:
    # every controller authorizes each request.
    SIDEBAR_ITEMS = [
      { label: "Keys", path: "/", match: %r{\A/(key(/|\z)|\z)}, visible_to: ->(user) { BroHub.config.cache.allows?(user, :view_keys) } },
      { label: "Purge", path: "/purge", match: %r{\A/purge}, visible_to: ->(user) { BroHub.config.cache.allows?(user, :purge) } },
      { label: "Flush", path: "/flush", visible_to: ->(user) { BroHub.config.cache.allows?(user, :flush) } },
      { label: "Audit log", path: "/audit", match: %r{\A/audit}, visible_to: ->(user) { BroHub.config.cache.allows?(user, :audit) } }
    ].freeze

    class << self
      # The store with that name (the first one when nil), wrapped for BroHub.
      # Raises UnknownStore, or UnsupportedStore for a cache that isn't a Redis cache store.
      def store(name = nil)
        config = BroHub.config.cache
        name = name.presence&.to_s || config.store_names.first
        source = config.stores.find { |key, _| key.to_s == name }&.last
        raise UnknownStore, "No cache store named #{name.inspect}" unless source

        RedisStore.new(name, source.respond_to?(:call) ? source.call : source)
      end
    end
  end
end
