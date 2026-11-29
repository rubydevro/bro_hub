require "test_helper"

class BroHub::Cache::ConfigurationTest < ActiveSupport::TestCase
  setup { @config = BroHub::Cache::Configuration.new }

  def user_with(*permissions)
    @config.can_view_keys = ->(_) { permissions.include?(:view_keys) }
    @config.can_view_values = ->(_) { permissions.include?(:view_values) }
    @config.can_delete = ->(_) { permissions.include?(:delete) }
    @config.can_purge = ->(_) { permissions.include?(:purge) }
    @config.can_flush = ->(_) { permissions.include?(:flush) }
    @config.can_audit = ->(_) { permissions.include?(:audit) }
    Object.new
  end

  test "everything is denied by default" do
    user = Object.new
    BroHub::Cache::Configuration::PERMISSIONS.each { |permission| assert_not @config.allows?(user, permission), permission.to_s }
  end

  test "nobody signed in has no permissions" do
    user_with(*BroHub::Cache::Configuration::PERMISSIONS)
    BroHub::Cache::Configuration::PERMISSIONS.each { |permission| assert_not @config.allows?(nil, permission) }
  end

  test "higher permissions include the lower ones" do
    assert @config.allows?(user_with(:flush), :purge)
    assert @config.allows?(user_with(:flush), :delete)
    assert @config.allows?(user_with(:flush), :view_keys)
    assert @config.allows?(user_with(:purge), :delete)
    assert @config.allows?(user_with(:purge), :view_keys)
    assert @config.allows?(user_with(:delete), :view_keys)
    assert @config.allows?(user_with(:view_values), :view_keys)
  end

  test "lower permissions don't include the higher ones" do
    assert_not @config.allows?(user_with(:delete), :purge)
    assert_not @config.allows?(user_with(:purge), :flush)
    assert_not @config.allows?(user_with(:view_keys), :delete)
  end

  test "revealing values and auditing stand alone" do
    assert_not @config.allows?(user_with(:flush), :view_values)
    assert_not @config.allows?(user_with(:purge), :view_values)
    assert_not @config.allows?(user_with(:flush), :audit)
    assert_not @config.allows?(user_with(:audit), :view_keys)
    assert_not @config.allows?(user_with(:view_values), :delete)
  end

  test "an unknown permission is a mistake, not a denial" do
    assert_raises(ArgumentError) { @config.allows?(Object.new, :explode) }
  end

  test "purge and flush need a reason by default" do
    assert @config.reason_required?(:purge)
    assert @config.reason_required?(:flush)
    assert_not @config.reason_required?(:delete)
    assert_not @config.reason_required?(:reveal)
  end

  test "the default store is Rails.cache" do
    assert_equal [ "Rails.cache" ], @config.store_names
  end

  test "any key or audit access opens the section, but only audit access opens the audit log" do
    assert_not @config.allows_any?(user_with)
    assert @config.allows_any?(user_with(:view_keys))
    assert @config.allows_any?(user_with(:purge))
    assert @config.allows_any?(user_with(:audit))
    assert @config.allows_any?(user_with(:view_values))

    assert @config.audit_visible?(user_with(:audit))
    assert_not @config.audit_visible?(user_with(:flush))
    assert_not @config.audit_visible?(nil)
    assert_not @config.allows_any?(nil)
  end

  test "who is signed in comes from BroHub.config, not the cache config" do
    %i[ parent_controller current_user user_label require_ssl ].each { |name| assert_not_respond_to @config, name }
  end

  test "reason is kept out of the logs when the cache feature is on" do
    filtered = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters).filter("reason" => "ticket 7")
    assert_equal "[FILTERED]", filtered["reason"]
  end
end
