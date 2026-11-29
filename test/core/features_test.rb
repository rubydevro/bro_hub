require "test_helper"

class BroHub::FeaturesTest < ActiveSupport::TestCase
  test "features default to none" do
    assert_equal [], BroHub::Configuration.new.features
  end

  test "features accept strings and symbols" do
    config = BroHub::Configuration.new
    config.features = [ "env", :safe ]
    assert_equal %i[env safe], config.features
  end

  test "unknown feature is rejected" do
    error = assert_raises(ArgumentError) { BroHub::Configuration.new.features = [ :foo ] }
    assert_equal "Unknown BroHub feature :foo. Choose from :safe, :env, :apm, :cache.", error.message
  end

  test "apm without dead_bro fails with an instruction" do
    # Minitest 6 no longer ships minitest/mock, so swap the singleton method by hand.
    BroHub::Engine.singleton_class.alias_method :original_require_dead_bro, :require_dead_bro
    BroHub::Engine.define_singleton_method(:require_dead_bro) { raise LoadError }
    error = assert_raises(BroHub::MissingDependency) { BroHub::Engine.check_dependencies!([ :apm ]) }
    assert_equal %(BroHub's apm feature needs the dead_bro gem. Add gem "dead_bro" to your Gemfile, or remove :apm from config.features.), error.message
  ensure
    BroHub::Engine.singleton_class.alias_method :require_dead_bro, :original_require_dead_bro
  end

  test "FEATURES table" do
    assert_equal %i[safe env apm cache], BroHub::FEATURES.keys
    assert_equal({ namespace: "BroHub::Apm", label: "DeadBro · performance", accent: :violet, order: 30 }, BroHub::FEATURES[:apm])
    assert BroHub::FEATURES.frozen?
  end

  test "feature? and with_features" do
    refute BroHub.feature?(:env)
    BroHub::Testing.with_features(:env) do
      assert BroHub.feature?(:env)
      assert BroHub.feature?("env")
    end
    refute BroHub.feature?(:env)
  end
end
