# Configure Rails Environment
ENV["RAILS_ENV"] = "test"

require_relative "../test/dummy/config/environment"
require "rails/test_help"
require "bro_hub/testing"
require "webmock/minitest"

WebMock.disable_net_connect!

# The audit table, created fresh on every run (cheap with SQLite).
BroHub::Testing.load_schema

# The safe feature's test model with an encrypted attribute (test/dummy/app/models/secretive.rb). The dummy app's
# own table, so it lives here and not in the gem's migration.
ActiveRecord::Migration.suppress_messages do
  ActiveRecord::Base.connection.create_table(:secretives, force: true) do |t|
    t.text :name
    t.timestamps
  end
end

# Installs the console guards process-wide. They do nothing unless a console command is executing.
BroHub.config.safe.protected_urls = [ "tcp://127.0.0.1:9" ]
BroHub::Safe.shield.install
BroHub::Safe::Terminal.muted = true

# Helpers for the safe feature's tests: a clean slate for every test, and the console's moves without a console.
module SafeTesting
  def self.included(base)
    base.setup do
      BroHub::Safe::Review.delete_all
      BroHub::Safe::Command.delete_all
      BroHub::Safe::Unlock.delete_all
      BroHub::Safe::Session.delete_all
      Secretive.delete_all
      BroHub::Safe.shield.lock(silent: true)
    end
  end

  # Sets BroHub.config.safe values for the block, then puts them back.
  def with_safe_config(**values)
    config = BroHub.config.safe
    originals = values.keys.index_with { |name| config.public_send(name) }
    values.each { |name, value| config.public_send(:"#{name}=", value) }
    yield
  ensure
    originals.each { |name, value| config.public_send(:"#{name}=", value) }
  end

  # Starts a recorded session for the block, as if someone had opened a console.
  def with_session(username: "alice", reason: "testing")
    BroHub::Safe.recorder.start_session(username: username, reason: reason)
    yield BroHub::Safe.recorder.session
  ensure
    BroHub::Safe.recorder.finish_session
  end

  # Runs code the way the console would run what someone typed, from the "(irb)" file, so the guards see it as
  # typed at the console. Inside a recorded session: the current one, or one started (and finished) for it.
  def typed(code)
    return with_session { typed(code) } unless BroHub::Safe.recorder.session

    BroHub::Safe.executor.execute([ code ], console_path: "(irb)") { TOPLEVEL_BINDING.eval(code, "(irb)", 1) }
  end

  # Replaces object.name for the block (no mocking library needed).
  def stubbing(object, name, value)
    original = object.method(name)
    object.define_singleton_method(name) { |*, **| value }
    yield
  ensure
    object.define_singleton_method(name, original)
  end

  # Unlocks without a terminal: answers the question for the person.
  def unlock(*resources, justification: "ticket 123")
    stubbing(BroHub::Safe::Terminal, :ask, justification) { BroHub::Safe.shield.unlock(resources.presence || [ :all ]) }
  end

  # A console session as the recorder would have written it.
  def make_session(username: "alice", reason: "fix invoice", started: Time.current, **attributes)
    BroHub::Safe::Session.create!(username: username, reason: reason, started_at: started, **attributes)
  end
end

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

# For the apm feature's tests: the DeadBro API is stubbed (WebMock), never reached.
module ApmFixtures
  BASE = "http://deadbro.test/api/v1/hub".freeze

  # With REDIS_URL, Rails.cache is a real store and the API client caches responses in it: start every test empty.
  def self.included(base)
    base.setup { Rails.cache.clear }
  end

  def stub_hub(path, body = {}, status: 200, query: nil)
    stub = stub_request(:get, "#{BASE}/#{path}")
    stub = stub.with(query: query) if query
    stub.with(headers: { "Authorization" => "Bearer test-app-key" })
      .to_return(status: status, body: body.is_a?(String) ? body : body.to_json, headers: { "Content-Type" => "application/json" })
  end

  def overview_body(stats: { "total_requests" => 12_345, "error_count" => 61, "error_rate_pct" => 0.5, "slow_count" => 100, "slow_rate_pct" => 0.8 })
    {
      "application" => { "id" => 1, "name" => "Shop", "environment" => "production", "gem_version" => "0.2.34" },
      "last_request_at" => 2.minutes.ago.iso8601,
      "stats_24h" => stats,
      "hourly" => [ { "at" => 1.hour.ago.iso8601, "calls" => 100, "errors" => 1, "p50_ms" => 20.0, "p95_ms" => 180.5 },
                    { "at" => Time.current.iso8601, "calls" => 300, "errors" => 3, "p50_ms" => 22.0, "p95_ms" => 210.0 } ],
      "slowest_endpoints" => [ { "id" => 1, "name" => "ReportsController#show", "mean_duration_ms" => 1840.0, "samples" => 12 } ],
      "open_errors_24h" => 4, "active_findings" => 2,
      "latest_deploy" => { "revision" => "abc1234", "deployed_at" => 3.hours.ago.iso8601, "error_count" => 7 }
    }
  end

  # Swaps Rails.cache for the block (the test env uses a null store, or Redis).
  def with_rails_cache(store)
    original = Rails.method(:cache)
    Rails.singleton_class.silence_redefinition_of_method(:cache)
    Rails.define_singleton_method(:cache) { store }
    yield
  ensure
    Rails.singleton_class.silence_redefinition_of_method(:cache)
    Rails.define_singleton_method(:cache, original)
  end

  # Sets BroHub.config.apm values for the block, then puts them back.
  def with_apm_config(**values)
    config = BroHub.config.apm
    originals = values.keys.index_with { |name| config.public_send(name) }
    values.each { |name, value| config.public_send(:"#{name}=", value) }
    yield
  ensure
    originals.each { |name, value| config.public_send(:"#{name}=", value) }
  end
end

class ActiveSupport::TestCase
  include ApmFixtures
  setup { BroHub::AuditEvent.delete_all }
  include SafeTesting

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
