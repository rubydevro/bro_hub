require "test_helper"

class BroHub::Safe::SupervisorTest < ActiveSupport::TestCase
  test "console refuses to start when the schema is behind" do
    ActiveRecord::Base.connection.drop_table :bro_hub_console_unlocks
    error = assert_raises(BroHub::Safe::SchemaMissing) { BroHub::Safe::Supervisor.new.start(username: "jane", reason: "x") }
    assert_includes error.message, "bin/rails g bro_hub:install"
  ensure
    BroHub::Testing.load_schema
  end
end
