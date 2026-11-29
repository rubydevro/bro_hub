require "test_helper"

class SchemaTest < ActiveSupport::TestCase
  test "the migration creates everything the gem expects" do
    BroHub::Testing.load_schema
    assert_equal [], BroHub::Schema.missing
    assert BroHub::Schema.ready?
  end

  test "a missing column is named" do
    BroHub::Testing.load_schema
    ActiveRecord::Base.connection.remove_column :bro_hub_console_sessions, :client_ip
    assert_equal [ "bro_hub_console_sessions.client_ip" ], BroHub::Schema.missing
    assert_not BroHub::Schema.ready?
  ensure
    BroHub::Testing.load_schema
  end

  test "a missing table is named" do
    ActiveRecord::Base.connection.drop_table :bro_hub_console_reviews
    assert_equal [ "bro_hub_console_reviews" ], BroHub::Schema.missing
  ensure
    BroHub::Testing.load_schema
  end
end
