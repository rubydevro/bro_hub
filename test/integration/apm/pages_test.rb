require "test_helper"

class ApmPagesTest < ActionDispatch::IntegrationTest
  PAGES = %w[/ /endpoints /errors /queries /findings /deploys].freeze

  test "signed out and unauthorised people see nothing, and DeadBro is not even called" do
    PAGES.each do |page|
      get "/hub/apm#{page}"
      assert_includes [ 302, 403 ], response.status, page

      sign_in_as "viewer"
      get "/hub/apm#{page}"
      assert_response :forbidden, page
    end
    assert_not_requested :get, /deadbro\.test/
  end

  test "responses are never cached by the browser" do
    sign_in_as "admin"
    stub_hub("overview", overview_body)
    get "/hub/apm"
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "overview shows the numbers, the chart and the slowest endpoints" do
    sign_in_as "admin"
    stub_hub("overview", overview_body)

    get "/hub/apm"

    assert_response :success
    assert_select ".bh-title", /12,345/
    assert_select ".bh-stat-label", text: "error rate"
    assert_select "svg.dbh-bars", 2
    assert_select ".bh-row", text: /ReportsController#show/
    assert_select ".bh-row", text: /1\.84 s/
    assert_includes response.body, "abc1234"
  end

  test "overview says so when DeadBro has no request statistics instead of showing zeros" do
    sign_in_as "admin"
    stub_hub("overview", overview_body(stats: nil).merge("hourly" => nil))

    get "/hub/apm"

    assert_response :success
    assert_select ".bh-alert-error", /temporarily unavailable/
  end

  test "the sidebar shows the DeadBro section to people who may use it" do
    sign_in_as "admin"
    stub_hub("overview", overview_body)
    get "/hub/apm"
    assert_select ".bh-side a", text: /Endpoints/
    assert_select ".bh-side a", text: /SQL queries/
  end

  test "endpoints passes window and sort through and rejects anything else" do
    sign_in_as "admin"
    stub = stub_hub("endpoints", { "window" => "7d", "sort" => "error_rate", "endpoints" => [
      { "id" => 1, "name" => "OrdersController#index", "requests" => 1000, "mean_duration_ms" => 12.5, "error_count" => 60,
        "error_rate_pct" => 6.0, "slow_count" => 1, "n_plus_one_count" => 2, "cpu_heavy_count" => 0 } ] },
      query: { "window" => "7d", "sort" => "error_rate" })

    get "/hub/apm/endpoints", params: { window: "7d", sort: "error_rate", api_key: "steal", evil: "1" }

    assert_requested stub
    assert_select ".bh-row", text: /OrdersController#index/
    assert_select ".bh-tone-red", text: "6.0%"
    assert_select "a.bh-chip.is-on", text: "7d"
  end

  test "errors list links to the detail page, which shows endpoints and occurrences" do
    sign_in_as "admin"
    stub_hub("errors", { "total" => 1, "offset" => 0, "errors" => [
      { "id" => 7, "exception_class" => "NoMethodError", "message" => "undefined method 'x'", "top_frame" => "app/a.rb:1",
        "occurrences" => 42, "first_seen_at" => 2.days.ago.iso8601, "last_seen_at" => 1.hour.ago.iso8601 } ] },
      query: { "offset" => "0", "limit" => "25" })
    stub_hub("errors/7", { "id" => 7, "exception_class" => "NoMethodError", "message" => "undefined method 'x'", "top_frame" => "app/a.rb:1",
      "occurrences" => 42, "first_seen_at" => 2.days.ago.iso8601, "last_seen_at" => 1.hour.ago.iso8601,
      "affected_endpoints" => [ { "endpoint" => "OrdersController#show", "hits" => 40 } ],
      "recent_occurrences" => [ { "id" => 1, "endpoint" => "OrdersController#show", "path" => "/orders/1", "duration_ms" => 33.0, "at" => 1.hour.ago.iso8601 } ] })

    get "/hub/apm/errors"
    assert_select "a.bh-row[href$='/errors/7']", text: /NoMethodError/

    get "/hub/apm/errors/7"
    assert_response :success
    assert_select ".bh-row", text: /OrdersController#show/
    assert_select ".bh-row", text: %r{/orders/1}
  end

  test "an unknown error is a 404 page, not a crash" do
    sign_in_as "admin"
    stub_hub("errors/999", {}, status: 404)
    get "/hub/apm/errors/999"
    assert_response :not_found
  end

  test "a non-numeric error id is a 404 and never reaches DeadBro" do
    sign_in_as "admin"
    get "/hub/apm/errors/abc"
    assert_response :not_found
    assert_not_requested :get, /errors\/abc/
  end

  test "queries shows the normalized statement and passes search on" do
    sign_in_as "admin"
    stub = stub_hub("queries", { "window" => "7d", "sort" => "total_time", "queries" => [
      { "fingerprint" => "1", "query_type" => "SELECT", "sql" => "SELECT * FROM orders WHERE id = ?", "tables" => [ "orders" ],
        "executions" => 10, "total_duration_ms" => 1234.5, "avg_duration_ms" => 123.4, "max_duration_ms" => 300.0,
        "p95_request_ms" => 80.0, "n_plus_one_requests" => 3 } ] },
      query: { "search" => "orders", "offset" => "0", "limit" => "25" })

    get "/hub/apm/queries", params: { search: "orders" }

    assert_requested stub
    assert_select ".dbh-sql", /FROM orders WHERE id = \?/
    assert_select ".bh-tag", text: "3 N+1"
  end

  test "findings and deploys render" do
    sign_in_as "admin"
    stub_hub("findings", { "findings" => [ { "id" => 1, "kind" => "n_plus_one", "status" => "open", "title" => "N+1 in OrdersController#index",
      "recommendation" => "Add includes(:items)", "impact" => {}, "impact_ms_per_day" => 5400.0, "last_seen_at" => 1.hour.ago.iso8601 } ] })
    stub_hub("deploys", { "deploys" => [ { "id" => 1, "revision" => "abc1234", "deployed_at" => 1.day.ago.iso8601, "finished" => false,
      "error_count" => 3, "errors_per_hour" => 0.5 } ] })

    get "/hub/apm/findings"
    assert_select ".bh-row", text: /N\+1 in OrdersController#index/
    assert_select ".bh-row", text: /5\.4 s\/day/

    get "/hub/apm/deploys"
    assert_select ".bh-row", text: /abc1234/
    assert_select ".bh-tag", text: "live"
  end

  test "status shows the gem's own state next to DeadBro's settings" do
    sign_in_as "admin"
    stub_hub("settings", { "gem_version" => "0.2.34", "settings_updated_at" => 1.day.ago.iso8601,
      "settings" => { "sample_rate" => 100, "excluded_controllers" => [ "HealthController" ] } })

    get "/hub/apm/status"

    assert_response :success
    assert_select ".bh-dl dt", text: "dead_bro version"
    assert_includes response.body, ::DeadBro::VERSION
    assert_select ".bh-dl dt", text: "sample_rate"
    assert_includes response.body, "HealthController"
    assert_not_includes response.body, "test-app-key"
  end

  test "status flags a rejected API key" do
    sign_in_as "admin"
    stub_hub("settings", {}, status: 401)

    get "/hub/apm/status"

    assert_response :success
    assert_select ".bh-alert-error", /rejected/
    assert_select ".bh-title", /Needs attention/
  end

  test "when DeadBro is down every page still renders, with a notice" do
    sign_in_as "admin"
    stub_request(:get, /deadbro\.test/).to_timeout

    PAGES.each do |page|
      get "/hub/apm#{page}"
      assert_response :success, page
      assert_select ".bh-alert-error", /Could not reach DeadBro/, page
    end
  end
end
