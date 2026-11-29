require "test_helper"
require "pty"
require "timeout"

# Drives a real terminal session: the reason prompt, unlock! with a justification, lock!.
class BroHub::Safe::InteractiveConsoleTest < ActiveSupport::TestCase
  DUMMY = File.expand_path("../../dummy", __dir__)
  GEMFILE = ENV["BUNDLE_GEMFILE"].presence || File.expand_path("../../../Gemfile", __dir__)
  self.use_transactional_tests = false

  # What the console process wrote.
  teardown do
    BroHub::Safe::Review.delete_all
    BroHub::Safe::Command.delete_all
    BroHub::Safe::Unlock.delete_all
    BroHub::Safe::Session.delete_all
    BroHub::AuditEvent.delete_all
  end

  test "asks why, unlocks with a justification, and locks again" do
    env = { "RAILS_ENV" => "test", "BRO_HUB_SAFE_E2E" => "1", "BRO_HUB_SAFE_E2E_FREEZE" => "1", "CONSOLE_USER" => "jane", "CONSOLE_REASON" => "",
            "BRO_HUB_SAFE_E2E_SECRET" => "zzz-secret", "BUNDLE_GEMFILE" => GEMFILE }
    transcript = +""

    PTY.spawn(env, "bin/rails", "console", chdir: DUMMY) do |reader, writer, pid|
      say = lambda do |wait_for, input|
        Timeout.timeout(60) { transcript << reader.readpartial(4096) until clean(transcript).match?(wait_for) }
        writer.puts input
      end

      say.(/why are you using this console/, "checking invoice 12")
      say.(/:\d{3}>/, 'ENV["BRO_HUB_SAFE_E2E_SECRET"]')
      say.(/Access to env is protected/, "unlock! :env")
      say.(/say why/, "Ticket 99: customer asked")
      say.(/Unlocked\./, 'ENV["BRO_HUB_SAFE_E2E_SECRET"]')
      say.(/"zzz-secret"/, "lock!")
      say.(/Locked again/, 'Rails::Engine.subclasses.find { |e| e.name.to_s.end_with?("Hub::Engine") }.module_parent.frozen?')
      say.(/=> (true|false)/, "exit")
      Process.wait(pid)
    rescue Errno::EIO, PTY::ChildExited
      nil
    end

    session = BroHub::Safe::Session.order(:id).last
    assert_equal "checking invoice 12", session.reason
    assert_not session.open?

    access = session.unlocks.sole
    assert_equal "env", access.resources
    assert_equal "Ticket 99: customer asked", access.justification
    assert_not_nil access.ended_at

    reads = session.commands.chronological.select { |c| c.statements.include?("BRO_HUB_SAFE_E2E_SECRET") }
    assert_nil reads.first.unlock
    assert_equal access, reads.last.unlock
    assert_equal 1, clean(transcript).scan("zzz-secret").size, "the secret should only be printed once, while unlocked"
    assert_match(/=> true/, clean(transcript), "BroHub should be frozen in a console with freezing on")
  end

  private
    def clean(text)
      text.gsub(/\e\[[0-9;?]*[A-Za-z]/, "")
    end
end
