require "test_helper"

class BroHub::Safe::ConfigurationTest < ActiveSupport::TestCase
  test "enabled by environment" do
    config = BroHub::Safe::Configuration.new
    assert_equal false, config.enabled?
    config.protected_environments = %w[ test ]
    assert config.enabled?
  end

  test "enabled can be forced either way" do
    config = BroHub::Safe::Configuration.new
    config.enabled = true
    assert config.enabled?
    config.protected_environments = %w[ test ]
    config.enabled = false
    assert_not config.enabled?
  end

  test "secret looking ENV names are protected" do
    config = BroHub::Safe::Configuration.new
    %w[ AWS_SECRET_ACCESS_KEY STRIPE_API_KEY DATABASE_URL SECRET_KEY_BASE RAILS_MASTER_KEY MY_PASSWORD ].each do |name|
      assert config.protected_env_name?(name), "#{name} should be protected"
    end
    %w[ HOME PATH RAILS_ENV LANG ].each { |name| assert_not config.protected_env_name?(name), "#{name} should be open" }
  end

  test "load is only guarded at runtime, so YAML.load and friends aren't blocked by name" do
    config = BroHub::Safe::Configuration.new
    assert_equal %w[ Kernel#load Kernel.load ], config.runtime_only_methods
    assert_not_includes config.forbidden_methods, "Kernel#load"
    assert_not_includes config.forbidden_methods, "Kernel.load"
    assert_includes config.forbidden_methods, "Binding#eval"
    assert_includes config.forbidden_methods, "Method#super_method"
    assert_includes config.forbidden_methods, "UnboundMethod#super_method"
  end

  test "lock_down! freezes the lists" do
    config = BroHub::Safe::Configuration.new
    config.lock_down!
    assert config.frozen?
    assert_raises(FrozenError) { config.forbidden_methods << "x" }
    assert_raises(FrozenError) { config.runtime_only_methods << "x" }
    assert_raises(FrozenError) { config.forbidden_constants[:always] << "x" }
    assert_raises(FrozenError) { config.enabled = true }
  end

  test "only reviewers get in, and see the feature's audit rows" do
    config = BroHub::Safe::Configuration.new
    reviewer = Struct.new(:reviewer?).new(true)
    other = Struct.new(:reviewer?).new(false)
    assert_not config.allows_any?(reviewer), "nobody gets in by default"

    config.can_audit = ->(user) { user.reviewer? }
    assert config.allows_any?(reviewer)
    assert config.audit_visible?(reviewer)
    assert_not config.allows_any?(other)
    assert_not config.audit_visible?(other)
    assert_not config.allows_any?(nil)
    assert_not config.audit_visible?(nil)
  end

  test "the shared settings are BroHub.config's, not the feature's" do
    config = BroHub::Safe::Configuration.new
    %i[ parent_controller current_user user_label require_ssl ].each do |name|
      assert_not config.respond_to?(name), "#{name} belongs on BroHub.config"
    end
  end

  test "BroHub.config.safe is the feature's configuration" do
    assert_same BroHub.config.safe, BroHub::Safe.config
  end
end
