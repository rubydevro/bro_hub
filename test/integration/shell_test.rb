require "test_helper"

class ShellTest < ActionDispatch::IntegrationTest
  test "the hub root sends a signed-in person to their first section" do
    sign_in_as "auditor"
    get "/hub"
    assert_redirected_to "/hub/safe"

    sign_in_as "staff"
    get "/hub"
    assert_redirected_to "/hub/env"
  end

  test "nobody signed in sees nothing" do
    get "/hub"
    assert_response :forbidden
    assert_no_match(/SafeBro|EnvBro|CacheBro/, response.body)
  end

  test "features render inside the shell" do
    sign_in_as "auditor"
    get "/hub/safe"
    assert_response :success
    assert_select ".bh-top", /powered by\s+DeadBro/
    assert_select ".bh-brand a[href=?]", "https://www.deadbro.com"
    assert_select ".bh-top .bh-user", "auditor@example.com"
    assert_select ".bh-crumb", /SafeBro \/ Console sessions/
    assert_select ".bh-eyebrow", /Console sessions/
    assert_select "title", "Console sessions · SafeBro · Bro Hub"
  end

  test "the sidebar lists every section the person may see, in order, with links under the hub" do
    sign_in_as "admin"
    get "/hub/env"
    assert_equal [ "SafeBro · audit", "EnvBro · config", "DeadBro · performance", "CacheBro · cache", "Bro Hub" ], css_select(".bh-group-label").map(&:text)
    assert_select "a.bh-nav[href='/hub/safe']", /Sessions/
    assert_select "a.bh-nav[href='/hub/env']"
    assert_select "a.bh-nav[href='/hub/cache']"
    assert_select "a.bh-nav[href='/hub/apm']"
  end

  test "sections are hidden from people who may not use them" do
    sign_in_as "staff"
    get "/hub/env"
    assert_select ".bh-group-label", text: "EnvBro · config"
    assert_select ".bh-group-label", text: "SafeBro · audit", count: 0
    assert_select ".bh-group-label", text: "CacheBro · cache", count: 0
    assert_select ".bh-group-label", text: "DeadBro · performance", count: 0
  end

  test "a feature refuses people its config doesn't let in, even by URL" do
    sign_in_as "staff"
    get "/hub/safe"
    assert_response :forbidden
    assert_select ".bh-title", /Nothing here/
  end

  test "badges show only when they have something to say, and a broken one is skipped" do
    with_safe_items([ { label: "Sessions", path: "/", badge: -> { 3 } }, { label: "Rules", path: "/rules", badge: -> { 0 } },
                      { label: "Broken", path: "/broken", badge: -> { raise "boom" } } ]) do
      sign_in_as "auditor"
      get "/hub/safe"
      assert_response :success
      assert_select "a.bh-nav[href='/hub/safe'] .bh-badge", "3"
      assert_select "a.bh-nav[href='/hub/safe/rules'] .bh-badge", count: 0
      assert_select "a.bh-nav[href='/hub/safe/broken']"
      assert_select "a.bh-nav[href='/hub/safe/broken'] .bh-badge", count: 0
    end
  end

  test "sidebar items can be hidden per person" do
    with_safe_items([ { label: "Sessions", path: "/" }, { label: "Admin only", path: "/admin-only", visible_to: ->(user) { user.role == "admin" } } ]) do
      sign_in_as "auditor"
      get "/hub/safe"
      assert_select "a.bh-nav[href='/hub/safe']"
      assert_select "a.bh-nav[href='/hub/safe/admin-only']", count: 0

      sign_in_as "admin"
      get "/hub/safe"
      assert_select "a.bh-nav[href='/hub/safe/admin-only']"
    end
  end

  test "the current page is highlighted, in its own section only" do
    with_safe_items([ { label: "Sessions", path: "/" }, { label: "Flagged", path: "/flagged" } ]) do
      sign_in_as "admin"
      get "/hub/safe"
      assert_select "a.bh-nav.is-active", count: 1
      assert_select "a.bh-nav.is-active[href='/hub/safe']"

      get "/hub/env"
      assert_select "a.bh-nav.is-active", count: 1
      assert_select "a.bh-nav.is-active[href='/hub/env']"
    end
  end

  test "accent colours come through as custom properties" do
    sign_in_as "admin"
    get "/hub/safe"
    assert_select ".bh-group[style*='#f04f54']"
    assert_select ".bh-group[style*='#2ecc7a']"
    assert_select ".bh-group[style*='#4aa8f5']"
  end

  test "the shell sends pages that must not be cached with no-store" do
    sign_in_as "auditor"
    get "/hub"
    assert_equal "no-store", response.headers["Cache-Control"]
    get "/hub/safe"
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal "no-cache", response.headers["Pragma"]
  end

  test "the hub refuses plain HTTP when require_ssl is on" do
    with_config(require_ssl: true) do
      sign_in_as "auditor"
      get "/hub"
      assert_response :forbidden
      get "/hub/safe"
      assert_response :forbidden
    end
  end

  private
    # Swaps the safe section's sidebar items for the block. Only the sidebar changes: the pages stay the feature's.
    def with_safe_items(items)
      feature = BroHub::FEATURES[:safe]
      BroHub.register :safe, label: feature[:label], accent: feature[:accent], order: feature[:order], items: items,
        visible_to: ->(user) { BroHub.config.safe.allows_any?(user) }
      yield
    ensure
      BroHub.register_feature_sections!
    end
end
