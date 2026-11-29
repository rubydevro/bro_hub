# Configure Rails Environment
ENV["RAILS_ENV"] = "test"

require_relative "../test/dummy/config/environment"
require "rails/test_help"
require "bro_hub/testing"

# The audit table, created fresh on every run (cheap with SQLite).
BroHub::Testing.load_schema

# For the cache feature's tests that need a real Redis cache store (the dummy app only has one when REDIS_URL is
# set, see test/dummy/config/environments/test.rb): skips them with a message otherwise, and gives each test an
# empty namespace plus a key outside it that nothing may touch.
module RedisCacheTesting
  FOREIGN_KEY = "bro_hub_test_foreign:untouchable".freeze

  def self.included(base)
    base.setup do
      skip "needs Redis: set REDIS_URL (CI uses redis://localhost:6379/15)" unless ENV["REDIS_URL"].present?
      skip "needs the cache feature" unless BroHub.feature?(:cache)

      Rails.cache.clear # only the namespace
      raw_redis { |redis| redis.set(FOREIGN_KEY, "keep me") }
    end
    base.teardown { raw_redis { |redis| redis.del(FOREIGN_KEY) } if ENV["REDIS_URL"].present? }
  end

  def raw_redis(&)
    Rails.cache.redis.then(&)
  end

  def foreign_key_alive?
    raw_redis { |redis| redis.get(FOREIGN_KEY) } == "keep me"
  end

  # Writes keys to the cache the way the app would.
  def seed(*keys, **options)
    keys.each { |key| Rails.cache.write(key, "value of #{key}", **options) }
  end

  def store
    BroHub::Cache.store
  end

  # Sets BroHub.config.cache values for the block, then puts them back.
  def with_cache_config(**values)
    config = BroHub.config.cache
    originals = values.keys.index_with { |name| config.public_send(name) }
    values.each { |name, value| config.public_send(:"#{name}=", value) }
    yield
  ensure
    originals.each { |name, value| config.public_send(:"#{name}=", value) }
  end
end

class ActiveSupport::TestCase
  setup { BroHub::AuditEvent.delete_all }

  # config/credentials/test.yml.enc in the dummy app.
  def environment
    BroHub::Env::Environment.current
  end

  # A valid credentials file encrypted with some other key (e.g. another environment's).
  def foreign_cipher_text(yaml = { "x" => "1" }.to_yaml)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "other.key"), ActiveSupport::EncryptedFile.generate_key)
      BroHub::Env::EncryptedBlob.new(content_path: File.join(dir, "other.yml.enc"), key_path: File.join(dir, "other.key"),
        env_key: "ENV_BRO_UNSET_KEY", raise_if_missing_key: true).encrypt_string(yaml)
    end
  end

  # Runs the block as if the app had booted with this credentials file deployed.
  def with_deployed_file(cipher_text)
    Dir.mktmpdir do |dir|
      FileUtils.cp(environment.key_path, File.join(dir, "test.key"))
      File.binwrite(File.join(dir, "test.yml.enc"), cipher_text)
      deployed = BroHub::Env::Environment.new(name: "test", content_path: File.join(dir, "test.yml.enc"),
        key_path: File.join(dir, "test.key"), env_key: "ENV_BRO_UNSET_KEY")
      with_current_environment(deployed) { yield }
    end
  end

  def with_current_environment(env)
    BroHub::Env::Environment.singleton_class.alias_method :original_current, :current
    BroHub::Env::Environment.define_singleton_method(:current) { env }
    yield
  ensure
    BroHub::Env::Environment.singleton_class.alias_method :current, :original_current
  end

  def audit_entries
    BroHub::Env::AuditEvent.recent.to_a
  end

  # Sets config values for the block, then puts them back.
  def with_config(**values)
    originals = values.keys.index_with { |name| BroHub.config.public_send(name) }
    values.each { |name, value| BroHub.config.public_send(:"#{name}=", value) }
    yield
  ensure
    originals.each { |name, value| BroHub.config.public_send(:"#{name}=", value) }
  end
end

class ActionDispatch::IntegrationTest
  def sign_in_as(role)
    post "/role", params: { role: role, return_to: "/" }
  end

  def upload(cipher_text, filename = "test.yml.enc")
    file = Tempfile.new([ "env_bro", ".enc" ])
    file.binmode
    file.write(cipher_text)
    file.rewind
    Rack::Test::UploadedFile.new(file.path, "application/octet-stream", original_filename: filename)
  end

  # new_keys: [{ key:, secret_value: }], edits: [{ key:, secret_value: }] or [{ key:, remove: "1" }]
  def propose(new_keys: [], edits: [])
    indexed = ->(rows) { rows.each_with_index.to_h { |row, i| [ i.to_s, row ] } }
    post "/hub/env/proposal", params: { new_keys: indexed.(new_keys), edits: indexed.(edits) }
  end
end
