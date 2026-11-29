require "test_helper"

class BroHub::Apm::ApplicationHelperTest < ActionView::TestCase
  tests BroHub::Apm::ApplicationHelper

  test "a malformed time from the API renders as a dash, not a 500" do
    render html: apm_time("not-a-time-2026-99-99T99:99")
    assert_select "span.bh-cell-muted", "-"
  end

  test "a valid time renders relative, with the exact time on hover" do
    render html: apm_time(5.minutes.ago.utc.iso8601)
    assert_select "span[title]", /ago/
  end
end
