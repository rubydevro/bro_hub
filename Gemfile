source "https://rubygems.org"

# Specify your gem's dependencies in bro_hub.gemspec.
gemspec

gem "puma"

# The apm feature needs it (a host app that turns :apm on brings its own); not a gemspec dependency.
gem "dead_bro", group: %i[development test]

# Stubs DeadBro's API in the apm tests.
gem "webmock", group: :test

# Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
gem "rubocop-rails-omakase", require: false

# Database for the dummy app and tests (the host app brings its own).
gem "sqlite3"

# What Rails' :redis_cache_store needs for the cache feature's tests (a host app brings its own).
gem "redis", group: %i[development test]
