require "test_helper"

class BroHub::Safe::SshKeyFingerprintTest < ActiveSupport::TestCase
  SHA256 = "SHA256:KwYDpHdyNLaWNt+KwZOwVSJCvZiSeXsIG6PSVRvfu3w".freeze
  MD5 = "MD5:9f:2c:41:0a:b3:77:de:10:5e:88:c4:21:0b:6a:f2:93".freeze

  def with_env(vars)
    old = vars.keys.to_h { |k| [ k, ENV[k] ] }
    vars.each { |k, v| ENV[k] = v }
    yield
  ensure
    old.each { |k, v| ENV[k] = v }
  end

  def fingerprint = BroHub::Safe::Supervisor.new.current_ssh_key_fingerprint

  test "reads CONSOLE_SSH_KEY_FINGERPRINT" do
    with_env("CONSOLE_SSH_KEY_FINGERPRINT" => SHA256) { assert_equal SHA256, fingerprint }
    with_env("CONSOLE_SSH_KEY_FINGERPRINT" => " #{MD5}\n") { assert_equal MD5, fingerprint }
  end

  test "ignores values that are not a fingerprint" do
    [ "<script>alert(1)</script>", "SHA256:short", "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI", "#{SHA256} extra" ].each do |value|
      with_env("CONSOLE_SSH_KEY_FINGERPRINT" => value) { assert_nil fingerprint, value }
    end
  end

  test "is nil when nothing is known" do
    with_env("CONSOLE_SSH_KEY_FINGERPRINT" => nil) { assert_nil fingerprint }
  end

  test "the session stores it, and the audit log shows it when the session starts" do
    BroHub::Safe.recorder.start_session(username: "alice", reason: "x", ssh_key_fingerprint: SHA256)
    assert_equal SHA256, BroHub::Safe::Session.last.ssh_key_fingerprint
    assert_equal SHA256, BroHub::AuditEvent.where(event: "session_started").last.details["ssh_key"]
  ensure
    BroHub::Safe.recorder.finish_session
  end

  test "the audit log leaves it out when there is none" do
    BroHub::Safe.recorder.start_session(username: "alice", reason: "x")
    assert_not BroHub::AuditEvent.where(event: "session_started").last.details.key?("ssh_key")
  ensure
    BroHub::Safe.recorder.finish_session
  end
end
