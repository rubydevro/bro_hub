require "test_helper"

# Every way of dumping ENV filters the protected values while the console is locked.
class BroHub::Safe::EnvGuardTest < ActiveSupport::TestCase
  setup { ENV["MY_SECRET"] = "hunter2" }
  teardown { ENV.delete("MY_SECRET") }

  # A boolean and a fixed message: on failure the dumped value (all of ENV) must not be printed into CI logs.
  %w[ ENV.each_value.to_a ENV.except("PATH").values ENV.assoc("MY_SECRET") ENV.rassoc("hunter2") ENV.invert.keys
      ENV.filter_map{|k,v|v} ].each do |code|
    test "#{code} does not leak a protected value" do
      assert_not typed(code).to_s.include?("hunter2"), "#{code} returned the protected value"
    end
  end

  test "pretty printing ENV (what IRB shows) filters protected values" do
    assert_not typed("PP.pp(ENV, +'')").include?("hunter2"), "pretty_print returned the protected value"
  end

  # ENV's own C methods hand values to a block without going through the guarded #each.
  %w[ ENV.keep_if{true} ENV.select!{true} ENV.filter!{true} ENV.reject!{false} ENV.delete_if{false} ENV.shift
      ENV.replace(ENV.to_h) ENV.delete("MY_SECRET") ENV.update("MY_SECRET"=>"x"){|_,old,_|old}
      ENV.merge!("MY_SECRET"=>"x"){|_,old,_|old} ].each do |code|
    test "#{code} is protected while locked" do
      with_session do |session|
        assert_raises(BroHub::Safe::ProtectedResource) { typed(code) }
        assert session.commands.chronological.last.suspicious?
      end
      assert_equal "hunter2", ENV["MY_SECRET"], "ENV must be left as it was"
    end
  end

  test "harmless writes still work: deleting an ordinary variable, merging without a block" do
    ENV["BRO_HUB_PLAIN"] = "1"
    assert_equal "1", typed('ENV.delete("BRO_HUB_PLAIN")')
    typed('ENV.update("BRO_HUB_PLAIN" => "2")')
    assert_equal "2", ENV["BRO_HUB_PLAIN"]
  ensure
    ENV.delete("BRO_HUB_PLAIN")
  end

  test "unlocked, the same dumps show the value" do
    with_session do
      unlock :env
      assert_includes typed("ENV.each_value.to_a").to_s, "hunter2"
      assert_includes typed('ENV.assoc("MY_SECRET")').to_s, "hunter2"
      seen = []
      typed("ENV.keep_if { |k, v| true }")
      assert_equal "hunter2", ENV["MY_SECRET"]
      ENV.keep_if { |k, v| seen << v if k == "MY_SECRET"; true }
      assert_equal [ "hunter2" ], seen
    end
  end
end
