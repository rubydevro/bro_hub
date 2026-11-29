require "test_helper"

class BroHub::Apm::ConfigurationTest < ActiveSupport::TestCase
  setup { @config = BroHub::Apm::Configuration.new }

  test "nobody may view until the host says so" do
    assert_not @config.allows?(Struct.new(:role).new("admin"))
    assert_not @config.allows?(nil)
  end

  test "the API key defaults to the one the dead_bro gem uses" do
    original = ::DeadBro.configuration.api_key
    ::DeadBro.configuration.api_key = "gem-key"
    assert_equal "gem-key", @config.api_key

    @config.api_key = "override"
    assert_equal "override", @config.api_key
  ensure
    ::DeadBro.configuration.api_key = original
  end

  test "no key at all is nil, not an empty string" do
    original = ::DeadBro.configuration.api_key
    ::DeadBro.configuration.api_key = nil
    assert_nil @config.api_key
  ensure
    ::DeadBro.configuration.api_key = original
  end

  test "the base URL follows the same environment switches as the dead_bro client" do
    original = ::DeadBro.configuration.ruby_dev
    assert_equal "https://www.deadbro.com", @config.base_url

    ENV["USE_STAGING_ENDPOINT"] = "1"
    assert_equal "https://deadbro.aberatii.com", @config.base_url
    ENV.delete("USE_STAGING_ENDPOINT")

    ::DeadBro.configuration.ruby_dev = true
    assert_equal "http://localhost:3100", @config.base_url

    @config.base_url = "https://example.test/"
    assert_equal "https://example.test", @config.base_url
  ensure
    ENV.delete("USE_STAGING_ENDPOINT")
    ::DeadBro.configuration.ruby_dev = original
  end
end
