require "test_helper"

# Every way of dumping ENV filters the protected values while the console is locked.
class BroHub::Safe::EnvGuardTest < ActiveSupport::TestCase
  setup { ENV["MY_SECRET"] = "hunter2" }
  teardown { ENV.delete("MY_SECRET") }

  %w[ ENV.each_value.to_a ENV.except("PATH").values ENV.assoc("MY_SECRET") ENV.rassoc("hunter2") ENV.invert.keys
      ENV.filter_map{|k,v|v} ].each do |code|
    test "#{code} does not leak a protected value" do
      assert_not_includes typed(code).to_s, "hunter2"
    end
  end

  test "unlocked, the same dumps show the value" do
    with_session do
      unlock :env
      assert_includes typed("ENV.each_value.to_a").to_s, "hunter2"
      assert_includes typed('ENV.assoc("MY_SECRET")').to_s, "hunter2"
    end
  end
end
