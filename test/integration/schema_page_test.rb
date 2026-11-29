require "test_helper"

class SchemaPageTest < ActionDispatch::IntegrationTest
  test "hub pages ask for the migration instead of failing" do
    ActiveRecord::Base.connection.drop_table :bro_hub_console_reviews
    get "/hub/audit"
    assert_response :service_unavailable
    assert_includes response.body, "bin/rails g bro_hub:install"
    assert_includes response.body, "bin/rails db:migrate"
    assert_equal "no-store", response.headers["Cache-Control"]
  ensure
    BroHub::Testing.load_schema
  end

  test "the migrate page wins over the hub's own authorization" do
    ActiveRecord::Base.connection.drop_table :bro_hub_console_reviews
    # Signed out, the audit page's require_auditor would answer 403 on a healthy schema.
    get "/hub/audit"
    assert_response :service_unavailable
    assert_no_match(/Nothing here/, response.body)
  ensure
    BroHub::Testing.load_schema
  end
end
