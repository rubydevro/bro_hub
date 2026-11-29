require "test_helper"
require "open3"
require "json"

# lock_down! freezes BroHub itself, which would break the rest of this suite, so it runs in a child process: a
# `rails runner` in the dummy app.
class BroHub::Safe::LockDownTest < ActiveSupport::TestCase
  DUMMY = File.expand_path("../dummy", __dir__)
  GEMFILE = ENV["BUNDLE_GEMFILE"].presence || File.expand_path("../../Gemfile", __dir__)

  def run_locked_down(code)
    script = <<~RUBY
      BroHub::Safe.lock_down!
      swap = ->(object, name) do
        object.instance_variable_set(name, Object.new)
        "swapped"
      rescue FrozenError
        "frozen"
      end
      puts "RESULT=" + (#{code}).to_json
    RUBY
    out, err, status = Open3.capture3({ "RAILS_ENV" => "test", "BUNDLE_GEMFILE" => GEMFILE }, "bin/rails", "runner", script, chdir: DUMMY)
    assert status.success?, "runner failed:\n#{out}\n#{err}"
    JSON.parse(out[/^RESULT=(.*)$/, 1].to_s)
  end

  test "the module can't have its collaborators swapped" do
    result = run_locked_down(<<~RUBY)
      { safe_frozen: BroHub::Safe.frozen?, shield: swap.(BroHub::Safe, :@shield), executor: swap.(BroHub::Safe, :@executor),
        recorder: swap.(BroHub::Safe, :@recorder), still_a_shield: BroHub::Safe.shield.class.name }
    RUBY
    assert result["safe_frozen"]
    assert_equal "frozen", result["shield"]
    assert_equal "frozen", result["executor"]
    assert_equal "frozen", result["recorder"]
    assert_equal "BroHub::Safe::Shield", result["still_a_shield"]
  end

  test "BroHub itself and every configuration are frozen" do
    result = run_locked_down(<<~RUBY)
      { hub: BroHub.frozen?, config: BroHub.config.frozen?,
        features: [ BroHub.config.safe, BroHub.config.env, BroHub.config.cache, BroHub.config.apm ].map(&:frozen?),
        hub_config: swap.(BroHub, :@config), hub_registry: swap.(BroHub, :@registry), safe_config: swap.(BroHub.config, :@safe),
        env_config: swap.(BroHub.config, :@env), via_engine: swap.(Rails::Engine.subclasses.find { |e| e.name == "BroHub::Engine" }.module_parent, :@config) }
    RUBY
    assert result["hub"], "BroHub should be frozen"
    assert result["config"], "BroHub.config should be frozen"
    assert_equal [ true ] * 4, result["features"]
    %w[ hub_config hub_registry safe_config env_config via_engine ].each { |name| assert_equal "frozen", result[name], name }
  end

  test "everything still works after freezing, including constants that hadn't been autoloaded yet" do
    result = run_locked_down(<<~RUBY)
      { session: BroHub::Safe::Session.name, count: BroHub::Safe::Session.count, review: BroHub::Safe::Review.table_name,
        sections: BroHub.registry.class.name, styles: BroHub.styles.size > 0, skull: BroHub.skull_data_uri.start_with?("data:"),
        features: BroHub.config.features.map(&:to_s), validator: BroHub::Safe.validator.class.name }
    RUBY
    assert_equal "BroHub::Safe::Session", result["session"]
    assert_equal "bro_hub_console_reviews", result["review"]
    assert result["styles"]
    assert result["skull"]
    assert_includes result["features"], "safe"
  end
end
