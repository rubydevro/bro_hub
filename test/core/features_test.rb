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
    BroHub::Engine.define_singleton_method(:require_dead_bro) { raise LoadError.new("cannot load such file -- dead_bro").tap { |e| e.define_singleton_method(:path) { "dead_bro" } } }
    error = assert_raises(BroHub::MissingDependency) { BroHub::Engine.check_dependencies!([ :apm ]) }
    assert_equal %(BroHub's apm feature needs the dead_bro gem. Add gem "dead_bro" to your Gemfile, or remove :apm from config.features.), error.message
  ensure
    BroHub::Engine.singleton_class.alias_method :require_dead_bro, :original_require_dead_bro
  end

  test "a LoadError raised inside an installed dead_bro is not reported as a missing gem" do
    BroHub::Engine.singleton_class.alias_method :original_require_dead_bro, :require_dead_bro
    BroHub::Engine.define_singleton_method(:require_dead_bro) { raise LoadError.new("cannot load such file -- something_else").tap { |e| e.define_singleton_method(:path) { "something_else" } } }
    error = assert_raises(LoadError) { BroHub::Engine.check_dependencies!([ :apm ]) }
    assert_equal "something_else", error.path
  ensure
    BroHub::Engine.singleton_class.alias_method :require_dead_bro, :original_require_dead_bro
  end

  test "FEATURES table" do
    assert_equal %i[safe env apm cache], BroHub::FEATURES.keys
    assert_equal({ namespace: "BroHub::Apm", label: "DeadBro · performance", accent: :violet, order: 30 }, BroHub::FEATURES[:apm])
    assert BroHub::FEATURES.frozen?
  end

  test "feature? and with_features" do
    previous = BroHub.config.features
    BroHub::Testing.with_features(:env) do
      assert BroHub.feature?(:env)
      assert BroHub.feature?("env")
      refute BroHub.feature?(:safe)
    end
    assert_equal previous, BroHub.config.features
  end

  test "with_features rebuilds the sidebar, and puts it back" do
    previous = BroHub.registry.map(&:key)
    BroHub::Testing.with_features(:cache, :env) do
      assert_equal %i[env cache], BroHub.registry.map(&:key)
    end
    assert_equal previous, BroHub.registry.map(&:key)
  end

  test "one section per enabled feature, labelled, coloured and ordered from FEATURES" do
    BroHub::Testing.with_features(:cache, :safe) do
      safe, cache = BroHub.registry.to_a
      assert_equal [ :safe, "SafeBro · audit", "SafeBro", "#f04f54", 10 ], [ safe.key, safe.label, safe.name, safe.accent, safe.order ]
      assert_equal [ :cache, "CacheBro · cache", "#4aa8f5", 40 ], [ cache.key, cache.label, cache.accent, cache.order ]
      assert_equal BroHub::Safe::SIDEBAR_ITEMS.map { |item| item[:label] }, safe.items.map(&:label)
    end
  end

  test "a section is visible and audited as its feature config says" do
    admin, nobody = User.new("admin"), User.new("nobody")
    safe = BroHub.registry[:safe]
    assert safe.visible_to?(admin)
    assert safe.audited_by?(admin)
    assert_not safe.visible_to?(nobody)
    assert_not safe.audited_by?(nobody)
  end

  test "feature configs refuse by default and never let in a signed-out person" do
    %i[safe env apm cache].each do |key|
      config = BroHub.config.public_send(key).class.new
      assert_not config.allows_any?(Object.new), key
      assert_not config.allows_any?(nil), key
      assert_not config.audit_visible?(nil), key
    end
    assert_same BroHub.config.safe, BroHub.config.safe
  end

  test "a feature's audit rows follow its top permission, except apm, which keeps none" do
    { safe: :can_audit=, env: :can_review=, cache: :can_audit= }.each do |key, setter|
      config = BroHub.config.public_send(key).class.new
      config.public_send(setter, ->(_user) { true })
      assert config.allows_any?(Object.new), key
      assert config.audit_visible?(Object.new), key
    end
    apm = BroHub::Apm::Configuration.new
    apm.can_view = ->(_user) { true }
    assert apm.allows_any?(Object.new)
    assert_not apm.audit_visible?(Object.new)
  end
end
