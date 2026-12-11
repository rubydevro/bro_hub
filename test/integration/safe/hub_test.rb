require "test_helper"

# The safe feature as a section of the hub (mounted at /hub in the dummy app).
class SafeHubTest < ActionDispatch::IntegrationTest
  test "the hub sends an auditor to the safe feature, and keeps everyone else out" do
    get "/hub"
    assert_response :forbidden

    # staff reviews EnvBro proposals, nothing more.
    sign_in_as "staff"
    get "/hub"
    assert_redirected_to "/hub/env"
    get "/hub/safe"
    assert_response :forbidden
    get "/hub/env"
    assert_select ".bh-group-label", text: /SafeBro/, count: 0

    sign_in_as "auditor"
    get "/hub"
    assert_redirected_to "/hub/safe"
  end

  test "the console's key moments are in BroHub's audit log, for auditors only" do
    BroHub::Safe.recorder.start_session(username: "alice", reason: "fix invoice")
    BroHub::Safe.recorder.finish_session

    sign_in_as "auditor"
    get "/hub/audit"
    assert_response :success
    assert_select "a.bh-row", /Session started/
    assert_select "a.bh-row", /alice/

    # staff sees the audit log for EnvBro, without the console's rows.
    sign_in_as "staff"
    get "/hub/audit"
    assert_response :success
    assert_select "a.bh-row", text: /alice/, count: 0
  end

  test "the safe feature renders inside the shell with its own sidebar section" do
    make_session
    sign_in_as "auditor"
    get "/hub/safe"
    assert_response :success
    assert_select ".bh-top .bh-user", "auditor@example.com"
    assert_select ".bh-group-label", "SafeBro · audit"
    assert_select "a.bh-nav.is-active[href='/hub/safe']", /Sessions/
    assert_select "a.bh-nav[href='/hub/safe/flagged']"
    assert_select "a.bh-nav[href='/hub/safe/unlocks']"
    assert_select "a.bh-nav[href='/hub/safe/rules']"
    assert_select ".bh-crumb", /SafeBro \/ Console sessions/
  end

  test "the sidebar badge counts sessions waiting for a verdict" do
    2.times { make_session }
    make_session.reviews.create!(reviewer: "bob", status: :approved)
    sign_in_as "auditor"
    get "/hub/safe/rules"
    assert_select "a.bh-nav[href='/hub/safe'] .bh-badge", "2"
  end

  test "links and the review form work under the hub's mount point" do
    first = make_session(reason: "first", started: 2.hours.ago)
    second = make_session(reason: "second", started: 1.hour.ago)
    sign_in_as "auditor"

    get "/hub/safe"
    assert_select "a.bh-row[href^='/hub/safe/sessions/#{second.id}']"

    get "/hub/safe/sessions/#{second.id}"
    assert_select "form[action=?]", "/hub/safe/sessions/#{second.id}/reviews"
    assert_select ".bh-crumb-actions a", /All sessions/

    post "/hub/safe/sessions/#{second.id}/reviews", params: { review: { status: "approved" }, filter_status: "pending" }
    assert_redirected_to "/hub/safe/sessions/#{first.id}?status=pending"
  end

  test "a session shows its SSH key, and the other names that key was used under" do
    key = "SHA256:KwYDpHdyNLaWNt+KwZOwVSJCvZiSeXsIG6PSVRvfu3w"
    session = make_session(username: "alice", ssh_key_fingerprint: key)
    make_session(username: "mallory", ssh_key_fingerprint: key)
    make_session(username: "bob", ssh_key_fingerprint: "SHA256:#{"A" * 43}")
    sign_in_as "auditor"

    get "/hub/safe/sessions/#{session.id}"
    assert_select "#ssh-key code", key
    assert_select "#ssh-key .bh-tone-amber", "Also used as mallory"
    assert_select "#ssh-key a[href*='ssh_key=']", "Every session with this key"

    get "/hub/safe", params: { status: "all" }
    assert_select "code.bh-ssh-key[title='#{key}']", 2
    assert_select ".bh-tag", text: "shared key", count: 2

    get "/hub/safe", params: { status: "all", ssh_key: key }
    assert_select "a.bh-row", 2
    assert_select "a.bh-row", text: /bob/, count: 0
  end

  test "a session without an SSH key says so" do
    session = make_session(username: "alice")
    sign_in_as "auditor"

    get "/hub/safe/sessions/#{session.id}"
    assert_select "#ssh-key", "unknown"
    get "/hub/safe", params: { status: "all" }
    assert_select "a.bh-row", /no key/
  end

  test "the review tabs keep the other filters" do
    sign_in_as "auditor"
    get "/hub/safe", params: { username: "dave", status: "pending" }
    assert_select ".bh-crumb-actions a.is-active", "Pending"
    assert_select ".bh-crumb-actions a[href*='username=dave'][href*='status=flagged']", "Flagged"
  end

  test "flagged commands lists blocked and suspicious ones, newest first, linking to the session" do
    session = make_session(username: "carol")
    session.commands.create!(statements: "puts 1")
    older = session.commands.create!(statements: "ENV['X']", status: :suspicious, flag_reason: "Command mentions ENV.", created_at: 2.hours.ago)
    newer = session.commands.create!(statements: "eval('x')", status: :blocked, flag_reason: "Calling eval is not allowed.", created_at: 1.hour.ago)

    sign_in_as "auditor"
    get "/hub/safe/flagged"
    assert_response :success
    assert_select ".bh-title", /2\s+commands/
    rows = css_select("a.bh-row").map(&:text)
    assert_equal 2, rows.size
    assert_match(/eval/, rows.first)
    assert_match(/ENV/, rows.last)
    assert_no_match(/puts 1/, response.body)
    assert_select "a.bh-row[href='/hub/safe/sessions/#{session.id}']", 2
    assert_select ".bh-status", text: "Blocked"
    assert_select ".bh-status", text: "Ran"
    assert_operator newer.created_at, :>, older.created_at
  end

  test "unlocks lists who unlocked what and why" do
    session = make_session(username: "erin")
    access = session.unlocks.create!(justification: "Ticket 9 asked for it", resources: "credentials", started_at: Time.current)
    session.commands.create!(statements: "x", unlock: access)

    sign_in_as "auditor"
    get "/hub/safe/unlocks"
    assert_response :success
    assert_select ".bh-title", /1\s+unlock/
    assert_select "a.bh-row", /erin/
    assert_select "a.bh-row", /Ticket 9 asked for it/
    assert_select "a.bh-row .bh-tag.is-amber", "credentials"
    assert_select "a.bh-row .bh-tag", text: "open"
  end

  test "rules shows the effective configuration without secrets" do
    with_safe_config(protected_urls: [ "redis://:hunter2@cache.internal:6379" ], encryption_key: "k" * 32) do
      sign_in_as "auditor"
      get "/hub/safe/rules"
      assert_response :success
      assert_select ".bh-tag", "BroHub"
      assert_select ".bh-tag", "Kernel#eval"
      assert_select ".bh-tag", "Kernel#load"
      assert_select ".bh-tag", "cache.internal:6379"
      assert_no_match(/hunter2/, response.body)
      assert_no_match(/#{"k" * 32}/, response.body)
    end
  end

  test "rules warns that self review isn't prevented until console names are mapped" do
    sign_in_as "auditor"
    get "/hub/safe/rules"
    assert_select "#self-review-warning", /console_username/
    assert_select "dd", "not mapped (user_label is compared)"

    with_safe_config(console_username: ->(user) { user.email.split("@").first }) do
      get "/hub/safe/rules"
      assert_select "#self-review-warning", count: 0
      assert_select "dd", "mapped by console_username"
    end

    with_safe_config(allow_self_audit: true) do
      get "/hub/safe/rules"
      assert_select "#self-review-warning", count: 0
    end
  end

  test "the new pages need the same permission as the sessions" do
    %w[ flagged unlocks rules ].each do |page|
      get "/hub/safe/#{page}"
      assert_response :forbidden, "#{page} should be closed to nobody"
    end

    sign_in_as "staff"
    %w[ flagged unlocks rules ].each do |page|
      get "/hub/safe/#{page}"
      assert_response :forbidden, "#{page} should be closed to staff"
    end
  end

  test "the new pages are paged" do
    session = make_session
    (BroHub::Safe::ApplicationHelper::PER_PAGE + 1).times { |i| session.commands.create!(statements: "c#{i}", status: :suspicious, flag_reason: "r") }
    sign_in_as "auditor"
    get "/hub/safe/flagged"
    assert_select "a.bh-row", BroHub::Safe::ApplicationHelper::PER_PAGE
    assert_select "a", "Older →"
    get "/hub/safe/flagged", params: { page: 1 }
    assert_select "a.bh-row", 1
    assert_select "a", "← Newer"
  end
end
