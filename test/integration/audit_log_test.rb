require "test_helper"

class AuditLogTest < ActionDispatch::IntegrationTest
  # The suite must not depend on BRO_HUB_FEATURES: every test runs with the three features that keep audit rows.
  def run
    BroHub::Testing.with_features(:safe, :env, :cache) { super }
  end

  setup do
    @safe = BroHub::Audit.record(source: :safe, event: :keys_purged, user: "jane@example.com", target: "posts/*", count: 3,
      reason: "stale", sample: [ "posts/1", "posts/2" ])
    @env = BroHub::Audit.record(source: :env, event: :proposal_created, user: "joe@example.com", target: "stripe.key")
    BroHub::Audit.record(source: :apm, event: :seen, user: "nobody@example.com", target: "invisible")
  end

  test "nobody signed in is refused" do
    get "/hub/audit"
    assert_response :forbidden
    assert_no_match(/posts/, response.body)
  end

  test "each person sees the rows of the features they may audit, and only those" do
    sign_in_as "auditor"
    get "/hub/audit"
    assert_response :success
    assert_select ".bh-row", /Keys purged/
    assert_select ".bh-row", text: /Proposal created/, count: 0
    assert_select ".bh-row", text: /invisible/, count: 0

    sign_in_as "staff"
    get "/hub/audit"
    assert_select ".bh-row", /Proposal created/
    assert_select ".bh-row", text: /Keys purged/, count: 0
  end

  test "a feature nobody may audit through the hub never shows up, even by id" do
    sign_in_as "auditor"
    apm = BroHub::AuditEvent.find_by(source: "apm")
    get "/hub/audit/#{apm.id}"
    assert_response :not_found
    get "/hub/audit/#{@env.id}"
    assert_response :not_found
  end

  test "an entry has its own page" do
    sign_in_as "auditor"
    get "/hub/audit/#{@safe.id}"
    assert_response :success
    assert_select ".bh-title", /Keys purged/
    assert_select ".bh-cmd-code", /posts\/\*/
    assert_select ".bh-cmd-code", /posts\/2/
    assert_select ".bh-dl", /jane@example.com/
    assert_select ".bh-dl", /stale/
  end

  test "filters by gem, event, user and text" do
    sign_in_as "auditor"
    BroHub::Audit.record(source: :safe, event: :value_viewed, user: "amy@example.com", target: "users/9")

    get "/hub/audit", params: { event: "value_viewed" }
    assert_select ".bh-row", /users\/9/
    assert_select ".bh-row", text: /posts/, count: 0

    get "/hub/audit", params: { user: "jane@example.com" }
    assert_select ".bh-row", /posts/
    assert_select ".bh-row", text: /users\/9/, count: 0

    get "/hub/audit", params: { q: "stale" }
    assert_select ".bh-row", /posts/
    assert_select ".bh-row", text: /users\/9/, count: 0

    get "/hub/audit", params: { q: "%" }
    assert_select ".bh-row", text: /posts/, count: 0

    get "/hub/audit", params: { source: "env" }
    assert_select ".bh-row", text: /posts/, count: 0
  end

  test "rows of disabled features are not listed" do
    BroHub::Audit.record(source: :cache, event: :keys_purged, user: "jane", target: "cache-only")
    BroHub::Testing.with_features(:env) do
      sign_in_as "admin"
      get "/hub/audit"
      assert_response :success
      assert_select "a.bh-event", 1
      assert_select "a.bh-event", /Proposal created/
      assert_select "a", text: /CacheBro/, count: 0
      assert_select "a", text: /SafeBro/, count: 0
    end
  end

  test "the source filter names every enabled feature that may be audited" do
    sign_in_as "admin"
    get "/hub/audit"
    assert_select "a", text: "SafeBro"
    assert_select "a", text: "EnvBro"
  end

  test "AuditEvent.for_feature scopes by feature key" do
    assert_equal [ @safe ], BroHub::AuditEvent.for_feature(:safe).to_a
    assert_equal [ @env ], BroHub::AuditEvent.for_feature("env").to_a
  end

  test "pages through long logs" do
    sign_in_as "auditor"
    (BroHub::AuditEventsController::PER_PAGE + 5).times { |n| BroHub::Audit.record(source: :safe, event: :value_viewed, user: "a", target: "k#{n}") }

    get "/hub/audit"
    assert_select "a", "Older →"
    get "/hub/audit", params: { page: 1 }
    assert_select "a", "← Newer"
    assert_select "a", text: "Older →", count: 0
  end

  test "the sidebar links to it for people who may audit something" do
    sign_in_as "auditor"
    get "/hub/safe"
    assert_select ".bh-group-label", "Bro Hub"
    assert_select "a.bh-nav[href='/hub/audit']", /Audit log/

    get "/hub/audit"
    assert_select "a.bh-nav.is-active[href='/hub/audit']"
  end

  test "the sidebar has no link when nothing can be audited by this person" do
    registry = BroHub.registry
    registry.define_singleton_method(:audited_by) { |_user| [] }
    sign_in_as "auditor"
    get "/hub/safe"
    assert_select "a.bh-nav[href='/hub/audit']", count: 0
  ensure
    registry.singleton_class.remove_method(:audited_by)
  end

  test "the audit log is never cached" do
    sign_in_as "auditor"
    get "/hub/audit"
    assert_equal "no-store", response.headers["Cache-Control"]
  end
end
