require "test_helper"

class BroHub::Apm::ApiTest < ActiveSupport::TestCase
  setup { @api = BroHub::Apm::Api.new }

  test "sends the app's API key as a bearer token and parses the body" do
    stub = stub_hub("overview", { "ok" => true })
    assert_equal({ "ok" => true }, @api.overview)
    assert_requested stub
  end

  test "sends the environment next to the key" do
    stub = stub_hub("overview", { "ok" => true }).with(headers: { "X-DeadBro-Env" => ::DeadBro.env })
    @api.overview
    assert_requested stub
  end

  test "caches per environment so staging never reads production's cached page" do
    store = ActiveSupport::Cache::MemoryStore.new
    with_rails_cache(store) do
      stub = stub_hub("overview", { "n" => 1 })
      @api.overview
      ENV["DEADBRO_ENV"] = "staging"
      @api.overview
      assert_requested stub, times: 2
    ensure
      ENV.delete("DEADBRO_ENV")
    end
  end

  test "drops blank params and passes the rest" do
    stub = stub_hub("endpoints", {}, query: { "sort" => "error_rate", "window" => "7d" })
    @api.endpoints(sort: "error_rate", window: "7d", search: "", limit: nil)
    assert_requested stub
  end

  test "an error id is an integer, whatever the caller passed" do
    assert_raises(ArgumentError) { @api.error("1/../../settings") }
  end

  test "maps HTTP failures to error kinds" do
    { 401 => :unauthorized, 404 => :not_found, 503 => :unavailable, 504 => :unavailable, 500 => :bad_response }.each do |status, kind|
      stub_hub("deploys", {}, status: status)
      error = assert_raises(BroHub::Apm::Api::Error) { @api.deploys }
      assert_equal kind, error.kind, "HTTP #{status}"
    end
  end

  test "a body that is not JSON is a bad response, not a crash" do
    stub_hub("deploys", "<html>oops</html>")
    assert_equal :bad_response, assert_raises(BroHub::Apm::Api::Error) { @api.deploys }.kind
  end

  test "network trouble is :network" do
    stub_request(:get, "#{ApmFixtures::BASE}/deploys").to_timeout
    assert_equal :network, assert_raises(BroHub::Apm::Api::Error) { @api.deploys }.kind

    stub_request(:get, "#{ApmFixtures::BASE}/deploys").to_raise(Errno::ECONNREFUSED)
    assert_equal :network, assert_raises(BroHub::Apm::Api::Error) { @api.deploys }.kind
  end

  test "without an API key it does not call DeadBro at all" do
    with_apm_config(api_key: nil) do
      original = ::DeadBro.configuration.api_key
      ::DeadBro.configuration.api_key = nil
      assert_equal :not_configured, assert_raises(BroHub::Apm::Api::Error) { BroHub::Apm::Api.new.overview }.kind
      assert_not_requested :get, /deadbro/
    ensure
      ::DeadBro.configuration.api_key = original
    end
  end

  test "successful responses are cached for cache_ttl, failures are not" do
    store = ActiveSupport::Cache::MemoryStore.new
    with_rails_cache(store) do
      stub = stub_hub("overview", { "n" => 1 })
      2.times { @api.overview }
      assert_requested stub, times: 1

      stub_hub("deploys", {}, status: 503)
      2.times { assert_raises(BroHub::Apm::Api::Error) { @api.deploys } }
      assert_requested :get, "#{ApmFixtures::BASE}/deploys", times: 2
    end
  end

  test "cache_ttl 0 turns caching off" do
    store = ActiveSupport::Cache::MemoryStore.new
    with_apm_config(cache_ttl: 0) do
      with_rails_cache(store) do
        stub = stub_hub("overview", {})
        2.times { @api.overview }
        assert_requested stub, times: 2
      end
    end
  end

  test "the API key never appears in a cache key" do
    store = ActiveSupport::Cache::MemoryStore.new
    with_rails_cache(store) do
      stub_hub("overview", {})
      @api.overview
      assert store.instance_variable_get(:@data).keys.none? { |key| key.include?("test-app-key") }
    end
  end
end
