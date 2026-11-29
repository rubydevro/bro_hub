require "test_helper"

class BroHub::Safe::RecorderTest < ActiveSupport::TestCase
  test "records who, why and where" do
    with_session(username: "alice", reason: "fix invoice 12") do |session|
      assert_equal "alice", session.username
      assert_equal "fix invoice 12", session.reason
      assert_equal "console", session.source
      assert_equal Process.pid, session.pid
      assert_equal Socket.gethostname, session.hostname
      assert session.open?
    end
    assert_not BroHub::Safe::Session.last.open?
  end

  test "finishing closes an open unlock window" do
    with_session do |session|
      unlock
    end
    assert_not_nil BroHub::Safe::Unlock.last.ended_at
  end

  test "flags are recorded and notified" do
    events = []
    subscriber = ActiveSupport::Notifications.subscribe("command_flagged.bro_hub_safe") { |*, payload| events << payload }
    with_session do |session|
      command = BroHub::Safe.recorder.record_command("foo")
      BroHub::Safe.recorder.flag(command, :blocked, "because")
      assert_equal "because", command.reload.flag_reason
      assert command.blocked?
    end
    assert_equal "because", events.sole[:reason]
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  test "a failing notification subscriber doesn't break recording" do
    subscriber = ActiveSupport::Notifications.subscribe("session_started.bro_hub_safe") { raise "mail is down" }
    assert_nothing_raised { with_session { } }
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end
end
