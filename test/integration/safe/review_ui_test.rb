require "test_helper"

class SafeReviewUiTest < ActionDispatch::IntegrationTest
  test "nobody gets in without being an auditor" do
    get "/hub/safe"
    assert_response :forbidden

    sign_in_as "staff"
    get "/hub/safe"
    assert_response :forbidden

    sign_in_as "auditor"
    get "/hub/safe"
    assert_response :success
  end

  test "the list shows pending sessions by default, with flags" do
    pending = make_session(reason: "pending one")
    approved = make_session(reason: "approved one")
    approved.reviews.create!(reviewer: "bob", status: :approved)
    pending.commands.create!(statements: "x", status: :blocked)
    pending.unlocks.create!(justification: "j", resources: "all", started_at: Time.current)

    sign_in_as "auditor"
    get "/hub/safe"
    assert_select ".bh-row", /pending one/
    assert_select ".bh-row", text: /approved one/, count: 0
    assert_select ".bh-tag.is-red", /1 flagged/
    assert_select ".bh-tag.is-amber", /1 unlock/
    assert_select ".bh-title", /1\s+awaiting a verdict/
  end

  test "filters by status, user, date and attention" do
    flagged = make_session(username: "carol", reason: "carol flagged")
    flagged.reviews.create!(reviewer: "bob", status: :flagged, notes: "n")
    old = make_session(username: "dave", reason: "dave old", started: Date.new(2026, 1, 5).to_time)
    sensitive = make_session(username: "erin", reason: "erin unlocked")
    sensitive.unlocks.create!(justification: "j", resources: "all", started_at: Time.current)

    sign_in_as "auditor"

    get "/hub/safe", params: { status: "flagged" }
    assert_select ".bh-row", /carol flagged/
    assert_select ".bh-row", text: /erin/, count: 0

    get "/hub/safe", params: { status: "all", username: "dave" }
    assert_select ".bh-row", /dave old/
    assert_select ".bh-row", text: /carol/, count: 0

    get "/hub/safe", params: { status: "all", from: "2026-01-01", to: "2026-01-31" }
    assert_select ".bh-row", /dave old/
    assert_select ".bh-row", text: /erin/, count: 0

    get "/hub/safe", params: { status: "all", attention: "1" }
    assert_select ".bh-row", /erin unlocked/
    assert_select ".bh-row", text: /dave/, count: 0

    get "/hub/safe", params: { status: "all", from: "not a date" }
    assert_response :success
  end

  test "the session page shows commands, flags and the unlock justification" do
    session = make_session
    session.commands.create!(statements: "Invoice.find(12).update(paid: true)")
    access = session.unlocks.create!(justification: "Ticket 77 says so", resources: "credentials", started_at: Time.current)
    session.commands.create!(statements: "Rails.application.credentials.stripe", status: :suspicious, flag_reason: "Command mentions credentials.", unlock: access)
    session.commands.create!(statements: "eval('boom')", status: :blocked, flag_reason: "Calling eval is not allowed.")

    sign_in_as "auditor"
    get "/hub/safe/sessions/#{session.id}"
    assert_response :success
    assert_select "pre", "Invoice.find(12).update(paid: true)"
    assert_select ".bh-unlock", /Ticket 77 says so/
    assert_select ".bh-cmd.is-flagged.is-suspicious .bh-flag", "Flagged"
    assert_select ".bh-cmd.is-flagged.is-blocked .bh-flag", "Blocked"
    assert_select ".bh-cmd.is-sensitive", 1
    assert_select "form[action=?]", "/hub/safe/sessions/#{session.id}/reviews"
  end

  test "approving records the review and moves on to the next pending session" do
    first = make_session(reason: "first", started: 2.hours.ago)
    second = make_session(reason: "second", started: 1.hour.ago)

    sign_in_as "auditor"
    post "/hub/safe/sessions/#{second.id}/reviews", params: { review: { status: "approved", notes: "fine" }, filter_status: "pending" }

    assert_redirected_to "/hub/safe/sessions/#{first.id}?status=pending"
    assert second.reload.review_approved?
    review = second.reviews.sole
    assert_equal "auditor@example.com", review.reviewer
    assert_equal "fine", review.notes

    post "/hub/safe/sessions/#{first.id}/reviews", params: { review: { status: "approved" }, filter_status: "pending" }
    assert_redirected_to "/hub/safe?status=pending"
  end

  test "flagging without notes is refused" do
    session = make_session
    sign_in_as "auditor"
    post "/hub/safe/sessions/#{session.id}/reviews", params: { review: { status: "flagged", notes: "" } }
    assert_redirected_to %r{/hub/safe/sessions/#{session.id}}
    assert_empty session.reviews
    follow_redirect!
    assert_select ".bh-alert-error", /Notes/
  end

  test "an auditor can't review their own session" do
    own = make_session(username: "auditor@example.com")
    sign_in_as "auditor"

    get "/hub/safe/sessions/#{own.id}"
    assert_response :success
    assert_select "form[action=?]", "/hub/safe/sessions/#{own.id}/reviews", count: 0
    assert_select ".bh-hint", /your own session/

    post "/hub/safe/sessions/#{own.id}/reviews", params: { review: { status: "approved" } }
    assert_redirected_to "/hub/safe/sessions/#{own.id}"
    assert_equal "You can't review your own session.", flash[:alert]
    assert_empty own.reviews
  end

  test "an unknown review status is refused, not a 500" do
    session = make_session
    sign_in_as "auditor"
    post "/hub/safe/sessions/#{session.id}/reviews", params: { review: { status: "bogus" } }
    assert_redirected_to %r{/hub/safe/sessions/#{session.id}}
    assert_equal "Choose approve or flag.", flash[:alert]
    assert_empty session.reviews
  end

  test "self review can be allowed" do
    own = make_session(username: "auditor@example.com")
    sign_in_as "auditor"
    with_safe_config(allow_self_audit: true) do
      post "/hub/safe/sessions/#{own.id}/reviews", params: { review: { status: "approved" } }
    end
    assert_equal 1, own.reviews.count
  end

  test "staff can't post reviews" do
    session = make_session
    sign_in_as "staff"
    post "/hub/safe/sessions/#{session.id}/reviews", params: { review: { status: "approved" } }
    assert_response :forbidden
    assert_empty session.reviews
  end

  test "pages are never cached" do
    sign_in_as "auditor"
    get "/hub/safe"
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "SSL can be required" do
    sign_in_as "auditor"
    with_config(require_ssl: true) do
      get "/hub/safe"
      assert_response :forbidden
      https!
      get "/hub/safe"
      assert_response :success
    end
  end

  test "an auditor can't approve a session they ran under their console name" do
    with_console_username(->(user) { user.email.split("@").first }) do
      session = make_session(username: "admin") # admin's email is admin@example.com
      sign_in_as "admin"

      get "/hub/safe/sessions/#{session.id}"
      assert_response :success
      assert_select "form[action=?]", "/hub/safe/sessions/#{session.id}/reviews", count: 0

      post "/hub/safe/sessions/#{session.id}/reviews", params: { review: { status: "approved" } }
      assert_redirected_to "/hub/safe/sessions/#{session.id}"
      assert_equal "You can't review your own session.", flash[:alert]
      assert_equal 0, session.reviews.count
    end
  end

  test "the console name defaults to the user label" do
    assert_equal "auditor@example.com", BroHub.config.safe.console_username.call(User.for_role("auditor"))
  end

  test "errors of the safe feature are not turned into 403s, BroHub::Forbidden still is" do
    assert_nil BroHub::Safe::SessionsController.handler_for_rescue(BroHub::Safe::ProtectedResource.new(:env))
    assert_nil BroHub::Safe::SessionsController.handler_for_rescue(BroHub::Safe::ForbiddenCommand.new("x"))
    assert_nil BroHub::Safe::ReviewsController.handler_for_rescue(BroHub::Safe::Error.new("x"))
    assert_not_nil BroHub::Safe::SessionsController.handler_for_rescue(BroHub::Forbidden.new)

    sign_in_as "staff"
    get "/hub/safe"
    assert_response :forbidden
  end

  private
    def with_console_username(resolver)
      original = BroHub.config.safe.console_username
      BroHub.config.safe.console_username = resolver
      yield
    ensure
      BroHub.config.safe.console_username = original
    end
end
