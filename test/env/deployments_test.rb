require "test_helper"

class BroHub::Env::DeploymentsTest < ActiveSupport::TestCase
  def propose(key, created_at: Time.current)
    result = BroHub::Env::Editor.new(environment).apply([ { key: key, value: "v" } ], author: "dev@example.com")
    event = BroHub::Env::AuditEvent.create!(event: "proposal_created", environment: "test", user_label: "dev@example.com",
      proposal_token: result.proposal_token, file_digest: result.file_digest,
      details: { "changes" => [ { "action" => "set", "key" => key } ] }, created_at: created_at)
    [ result, event ]
  end

  # Proposes the given values on top of the current file and boots with it, as a merged-and-deployed proposal.
  def deploy_proposal(values)
    changes = values.map { |key, value| { key: key, value: value } }
    result = BroHub::Env::Editor.new(environment).apply(changes, author: "dev@example.com")
    event = BroHub::Env::AuditEvent.create!(event: "proposal_created", environment: "test", user_label: "dev@example.com",
      proposal_token: result.proposal_token, file_digest: result.file_digest,
      details: { "changes" => values.keys.map { |key| { "action" => "set", "key" => key } } })
    event.define_singleton_method(:file) { result.cipher_text }
    boot_with(event.file)
    event
  end

  def boot_with(cipher_text)
    with_deployed_file(cipher_text) { BroHub::Env::Deployments.track }
  end

  def encrypt(values)
    environment.encrypt(values)
  end

  test "records when a proposal's file is running, once" do
    result, proposal = propose("x")

    deployment = with_deployed_file(result.cipher_text) { BroHub::Env::Deployments.track }
    assert_equal "proposal_deployed", deployment.event
    assert_equal proposal, deployment.proposal
    refute deployment.modified_after_review?
    assert_equal [ "set x" ], deployment.keys
    assert_equal :live, proposal.reload.deployment_status

    assert_nil with_deployed_file(result.cipher_text) { BroHub::Env::Deployments.track }
    assert_equal 1, BroHub::Env::AuditEvent.deployments.count
  end

  test "recognizes a proposal re-encrypted after review by its embedded id" do
    result, proposal = propose("x")
    re_encrypted = environment.encrypt(environment.decrypt(result.cipher_text))
    refute_equal result.file_digest, BroHub::Env::Environment.digest(re_encrypted)

    deployment = with_deployed_file(re_encrypted) { BroHub::Env::Deployments.track }
    assert_equal proposal, deployment.proposal
    assert deployment.modified_after_review?
  end

  test "a file that did not come from EnvBro is recorded as credentials_deployed, without a proposal" do
    propose("x")
    deployment = with_deployed_file(environment.current_cipher_text) { BroHub::Env::Deployments.track }
    assert_equal "credentials_deployed", deployment.event
    assert_nil deployment.proposal
  end

  test "does nothing when disabled" do
    result, _ = propose("x")
    BroHub.config.env.track_deployments = false
    assert_nil with_deployed_file(result.cipher_text) { BroHub::Env::Deployments.track }
  ensure
    BroHub.config.env.track_deployments = true
  end

  test "never raises" do
    broken = BroHub::Env::Environment.new(name: "test", content_path: "/nonexistent", key_path: "/nonexistent", env_key: "X")
    broken.define_singleton_method(:ready?) { raise "boom" }
    assert_nil with_current_environment(broken) { BroHub::Env::Deployments.track }
  end

  test "statuses: live, deployed then replaced, superseded, pending" do
    first_result, first = propose("a", created_at: 3.hours.ago)
    _, skipped = propose("b", created_at: 2.hours.ago)
    second_result, second = propose("c", created_at: 1.hour.ago)

    with_deployed_file(first_result.cipher_text) { BroHub::Env::Deployments.track }
    assert_equal :live, first.reload.deployment_status
    assert_equal :pending, skipped.deployment_status

    with_deployed_file(second_result.cipher_text) { BroHub::Env::Deployments.track }
    _, newest = propose("d")

    assert_equal :deployed, first.reload.deployment_status
    assert_equal :superseded, skipped.reload.deployment_status
    assert_equal :live, second.reload.deployment_status
    assert_equal :pending, newest.deployment_status
  end

  test "rolling back to an earlier proposal makes it live again" do
    first = deploy_proposal("a" => "1")
    second = deploy_proposal("a" => "2")
    assert_equal second, BroHub::Env::AuditEvent.live_proposal
    boot_with(first.file)
    assert_equal first, BroHub::Env::AuditEvent.live_proposal
    assert_equal 3, BroHub::Env::AuditEvent.deployments.count
  end

  test "a file not made by EnvBro is recorded and nothing is live" do
    deploy_proposal("a" => "1")
    boot_with(encrypt("a" => "hand edited"))
    assert_nil BroHub::Env::AuditEvent.live_proposal
    assert_equal "credentials_deployed", BroHub::Env::AuditEvent.recent.first.event
  end

  test "booting twice with the same file records one row" do
    proposal = deploy_proposal("a" => "1")
    boot_with(proposal.file)
    assert_equal 1, BroHub::Env::AuditEvent.deployments.count
  end

  test "booting twice with the same hand-edited file records one row" do
    hand_edited = encrypt("a" => "hand edited")
    boot_with(hand_edited)
    boot_with(hand_edited)
    assert_equal 1, BroHub::Env::AuditEvent.deployments.count
  end

  test "the first boot with a file nobody proposed is recorded too" do
    hand_edited = encrypt("a" => "hand edited")
    deployment = boot_with(hand_edited)
    assert_equal "credentials_deployed", deployment.event
    assert_nil deployment.proposal
    assert_equal BroHub::Env::Environment.digest(hand_edited), deployment.file_digest
  end

  test "a proposal after a hand-edited file is live; the hand edit is no longer" do
    boot_with(encrypt("a" => "hand edited"))
    later = deploy_proposal("a" => "1")
    assert_equal later, BroHub::Env::AuditEvent.live_proposal
    assert_equal :live, later.deployment_status
  end

  test "statuses after a rollback" do
    first = deploy_proposal("a" => "1")
    second = deploy_proposal("a" => "2")
    boot_with(first.file)
    assert_equal :live, first.reload.deployment_status
    assert_equal :deployed, second.reload.deployment_status
  end

  test "statuses while a hand-edited file is running" do
    first = deploy_proposal("a" => "1")
    boot_with(encrypt("a" => "hand edited"))
    assert_equal :deployed, first.reload.deployment_status
  end

  test "a credentials_deployed row has no key names to show" do
    deployment = boot_with(encrypt("a" => "hand edited"))
    assert_equal [], deployment.keys
  end

  test "audit events are append-only, also before a reload" do
    event = BroHub::Env::AuditEvent.create!(event: "review_viewed", environment: "test", user_label: "a")
    assert_raises(ActiveRecord::ReadOnlyRecord) { event.update!(user_label: "b") }
    refute BroHub::Env::AuditEvent.new.readonly?
  end
end
