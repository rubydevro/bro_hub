require "test_helper"

class BroHub::ApplicationHelperTest < ActionView::TestCase
  tests BroHub::ApplicationHelper

  test "the hero can colour its subtitle" do
    render html: bro_hub_hero(title: "Sessions", subtitle: "page")
    assert_select ".bh-title-sub", "page"
    assert_select ".bh-title-sub.bh-tone-green", false

    render html: bro_hub_hero(title: "Sessions", subtitle: "page", subtitle_tone: :green)
    assert_select ".bh-title-sub.bh-tone-green", "page"
  end

  test "item links hang off the section base, the root item at the base itself" do
    item = ->(path) { BroHub::Section::Item.new(label: "x", path: path) }
    assert_equal "/hub/safe", bro_hub_link_path("/hub/safe", item.("/"))
    assert_equal "/hub/safe/rules", bro_hub_link_path("/hub/safe", item.("rules"))
    assert_equal "/", bro_hub_link_path("", item.("/"))
  end
end
