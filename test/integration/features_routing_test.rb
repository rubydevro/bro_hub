require "test_helper"

class FeaturesRoutingTest < ActionDispatch::IntegrationTest
  test "a disabled feature has no routes and no section" do
    BroHub::Testing.with_features(:env) do
      sign_in_as "admin"
      get "/hub/safe"
      assert_response :not_found
      get "/hub/env"
      assert_response :success
      assert_no_match "SafeBro · audit", response.body
    end
  end

  test "the hub root sends people to their first section" do
    sign_in_as "admin"
    get "/hub"
    assert_redirected_to "/hub/safe"
  end

  test "signed out gets 403 everywhere" do
    [ "/hub", "/hub/env", "/hub/safe", "/hub/cache", "/hub/apm", "/hub/audit" ].each do |path|
      get path
      assert_response :forbidden, path
    end
  end

  test "a user with no permissions gets 403, not a redirect" do
    sign_in_as "nobody"
    get "/hub"
    assert_response :forbidden
    get "/hub/safe"
    assert_response :forbidden
  end

  test "each enabled feature draws its routes under its key, with key-prefixed helpers" do
    assert_equal "/hub/safe", BroHub::Engine.routes.url_helpers.safe_root_path(script_name: "/hub")
    assert_equal "/hub/env", BroHub::Engine.routes.url_helpers.env_root_path(script_name: "/hub")
    assert_equal "/hub/cache", BroHub::Engine.routes.url_helpers.cache_root_path(script_name: "/hub")
    assert_equal "/hub/apm", BroHub::Engine.routes.url_helpers.apm_root_path(script_name: "/hub")
  end
end
