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
end
