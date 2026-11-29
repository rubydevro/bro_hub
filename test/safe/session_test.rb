require "test_helper"

class BroHub::Safe::SessionTest < ActiveSupport::TestCase
  test "needing_attention covers unlocks and flagged commands, not clean sessions" do
    clean = make_session
    clean.commands.create!(statements: "1")

    unlocked = make_session
    unlocked.unlocks.create!(justification: "j", resources: "all", started_at: Time.current)

    flagged = make_session
    flagged.commands.create!(statements: "x", status: :blocked)

    suspicious = make_session
    suspicious.commands.create!(statements: "y", status: :suspicious)

    assert_equal [ flagged, suspicious, unlocked ].map(&:id).sort, BroHub::Safe::Session.needing_attention.pluck(:id).sort
  end

  test "a review sets the review status and the latest review wins" do
    session = make_session
    assert session.review_pending?

    session.reviews.create!(reviewer: "bob", status: :flagged, notes: "looked at SSNs")
    assert session.reload.review_flagged?

    session.reviews.create!(reviewer: "carol", status: :approved)
    assert session.reload.review_approved?
    assert_equal 2, session.reviews.count
    assert_equal "carol", session.last_review.reviewer
  end

  test "flagging needs notes" do
    review = make_session.reviews.new(reviewer: "bob", status: :flagged)
    assert_not review.valid?
    assert review.errors[:notes].any?
  end

  test "review notes are encrypted at rest" do
    make_session.reviews.create!(reviewer: "bob", status: :flagged, notes: "very secret finding")
    raw = ActiveRecord::Base.connection.select_value("SELECT notes FROM bro_hub_console_reviews")
    assert_not_includes raw, "secret finding"
  end

  test "flagging notifies" do
    events = []
    subscriber = ActiveSupport::Notifications.subscribe("session_flagged.bro_hub_safe") { |*, payload| events << payload }
    make_session.reviews.create!(reviewer: "bob", status: :flagged, notes: "n")
    make_session.reviews.create!(reviewer: "bob", status: :approved)
    assert_equal 1, events.size
    assert_equal "bob", events.sole[:reviewer]
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  test "purge removes old sessions and their data, keeping flagged and recent ones" do
    old = make_session(started: 100.days.ago)
    old.commands.create!(statements: "x")
    old.unlocks.create!(justification: "j", resources: "all", started_at: 100.days.ago)
    old.reviews.create!(reviewer: "bob", status: :approved)
    old_flagged = make_session(started: 100.days.ago)
    old_flagged.reviews.create!(reviewer: "bob", status: :flagged, notes: "n")
    recent = make_session(started: 1.day.ago)

    assert_equal 1, BroHub::Safe::Session.purge!(older_than: 90.days)

    assert_not BroHub::Safe::Session.exists?(old.id)
    assert_equal 0, BroHub::Safe::Command.where(session_id: old.id).count
    assert_equal 0, BroHub::Safe::Unlock.where(session_id: old.id).count
    assert_equal 0, BroHub::Safe::Review.where(session_id: old.id).count
    assert BroHub::Safe::Session.exists?(old_flagged.id)
    assert BroHub::Safe::Session.exists?(recent.id)
  end

  test "purge can include flagged sessions, and nil retention keeps everything" do
    old_flagged = make_session(started: 100.days.ago)
    old_flagged.reviews.create!(reviewer: "bob", status: :flagged, notes: "n")

    assert_equal 0, BroHub::Safe::Session.purge!(older_than: nil)
    assert_equal 1, BroHub::Safe::Session.purge!(older_than: 90.days, keep_flagged: false)
  end

  test "the purge job uses the configured retention" do
    make_session(started: 10.days.ago)
    with_safe_config(retention: 5.days) { BroHub::Safe::PurgeJob.perform_now }
    assert_equal 0, BroHub::Safe::Session.count
  end

  test "purging a session removes its hub trail rows" do
    session = make_session(started: 100.days.ago)
    BroHub::Safe::Trail.record(:session_started, session: session)
    BroHub::Safe::Session.purge!(older_than: 90.days)
    assert_equal 0, BroHub::AuditEvent.for_feature(:safe).where(reference: session.id.to_s).count
  end

  test "purging keeps the trail of the sessions it keeps" do
    flagged = make_session(started: 100.days.ago)
    flagged.reviews.create!(reviewer: "bob", status: :flagged, notes: "n")
    recent = make_session(started: 1.day.ago)
    [ flagged, recent ].each { |session| BroHub::Safe::Trail.record(:session_started, session: session) }
    trail = -> { BroHub::AuditEvent.for_feature(:safe).where(reference: [ flagged.id.to_s, recent.id.to_s ]).count }

    assert_no_difference(trail) { BroHub::Safe::Session.purge!(older_than: 90.days) }
    assert BroHub::AuditEvent.for_feature(:safe).where(reference: flagged.id.to_s, event: "session_started").exists?
  end
end
