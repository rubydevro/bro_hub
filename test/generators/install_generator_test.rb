require "test_helper"
require "generators/bro_hub/install/install_generator"

class BroHub::Generators::InstallGeneratorTest < Rails::Generators::TestCase
  tests BroHub::Generators::InstallGenerator
  destination File.expand_path("../../tmp/generator_test", __dir__)

  setup do
    BroHub::Testing.record_rails_commands.clear
    prepare_destination
    FileUtils.mkdir_p File.join(destination_root, "config")
    File.write(File.join(destination_root, "config/routes.rb"), "Rails.application.routes.draw do\nend\n")
  end

  test "creates the initializer" do
    run_install
    assert_file "config/initializers/bro_hub.rb", /BroHub\.configure/
  end

  test "copies the migration" do
    run_install
    assert_equal [ "bro_hub:install:migrations" ], BroHub::Testing::RAILS_COMMANDS
  end

  test "mounts at the default path when not interactive" do
    run_install
    assert_file "config/routes.rb", %r{mount BroHub::Engine => "/bro_hub"}
  end

  test "mounts at --mount-path, normalizing slashes" do
    run_install "--mount-path=ops/bro/"
    assert_file "config/routes.rb", %r{mount BroHub::Engine => "/ops/bro"}
  end

  test "does not mount twice" do
    run_install
    run_install "--mount-path=/other"
    assert_file "config/routes.rb" do |content|
      assert_equal 1, content.scan("BroHub::Engine").size
    end
  end

  test "never overwrites an existing initializer" do
    FileUtils.mkdir_p File.join(destination_root, "config/initializers")
    File.write(File.join(destination_root, "config/initializers/bro_hub.rb"), "# mine\n")
    run_install "--force"
    assert_file "config/initializers/bro_hub.rb", /\A# mine\n\z/
  end

  test "renders the chosen features, commenting out the rest" do
    run_install "--features=env,safe", "--mount-path=/admin/bro"
    assert_file "config/initializers/bro_hub.rb" do |content|
      assert_includes content, "config.features = %i[ env safe ]"
      assert_includes content, "# config.cache.can_view_keys"
      assert_match(/^  config\.env\.can_review = /, content)
      assert_match(/^  config\.safe\.can_audit = /, content)
      assert_no_match(/^  config\.apm\.can_view/, content)
    end
  end

  test "the rendered initializer sets the chosen features" do
    run_install "--features=env,safe"
    config = evaluate_initializer
    assert_equal %i[ env safe ], config.features
    assert config.env.can_review.call(Struct.new(:admin?).new(true))
  end

  test "the initializer for every feature evaluates without error" do
    run_install "--features=env,safe,cache,apm"
    config = evaluate_initializer
    assert_equal %i[ env safe cache apm ], config.features
  end

  test "every commented setting names a real setting" do
    run_install "--features=env,safe,cache,apm"
    content = File.read(File.join(destination_root, "config/initializers/bro_hub.rb"))
    content.scan(/^\s*# config\.(env|safe|cache|apm)\.(\w+)\s*(?:\+?=)/) do |key, setting|
      assert BroHub::Configuration.new.public_send(key).respond_to?("#{setting}="), "#{key}.#{setting} does not exist"
    end
  end

  test "rejects an unknown feature" do
    assert_raises(Thor::Error) { run_install "--features=env,bogus" }
  end

  test "fresh install with --no-migrate does not migrate" do
    run_install "--features=env,safe", "--no-migrate"
    assert_equal [ "bro_hub:install:migrations" ], BroHub::Testing::RAILS_COMMANDS
  end

  test "--migrate runs db:migrate after copying migrations" do
    run_install "--features=env", "--migrate"
    assert_equal [ "bro_hub:install:migrations", "db:migrate" ], BroHub::Testing::RAILS_COMMANDS
  end

  test "without a terminal and without --migrate it does not migrate, and says so" do
    output = run_install "--features=env"
    refute_includes BroHub::Testing::RAILS_COMMANDS, "db:migrate"
    assert_includes output, "1. bin/rails db:migrate"
    assert_includes output, "was not run"
  end

  test "next steps name each feature's URL and the audit log" do
    output = run_install "--features=env,cache", "--mount-path=/ops", "--migrate"
    assert_includes output, "/ops/env"
    assert_includes output, "/ops/cache"
    assert_includes output, "/ops/audit"
    assert_not_includes output, "/ops/safe"
    assert_not_includes output, "bin/rails db:migrate"
  end

  test "running it again changes nothing but migrations" do
    run_install "--features=env", "--no-migrate"
    File.write(File.join(destination_root, "config/initializers/bro_hub.rb"), "# mine")
    BroHub::Testing.record_rails_commands.clear
    run_install "--features=env,safe", "--no-migrate"
    assert_file "config/initializers/bro_hub.rb", "# mine"
    assert_equal 1, File.read(File.join(destination_root, "config/routes.rb")).scan("mount BroHub::Engine").size
    assert_equal [ "bro_hub:install:migrations" ], BroHub::Testing::RAILS_COMMANDS
  end

  test "without --features and without a terminal, the defaults apply (apm because dead_bro is bundled)" do
    assert Gem.loaded_specs["dead_bro"], "this test expects dead_bro in the bundle"
    run_install
    assert_equal %i[ env safe cache apm ], evaluate_initializer.features
  end

  test "rejects an empty --features" do
    error = assert_raises(Thor::Error) { run_install "--features=" }
    assert_match(/at least one/, error.message)
  end

  test "an app without apm gets no apm hint line when apm is on, and one when it is off" do
    run_install "--features=env,safe,cache,apm"
    assert_no_match(/add :apm/, File.read(File.join(destination_root, "config/initializers/bro_hub.rb")))
    FileUtils.rm File.join(destination_root, "config/initializers/bro_hub.rb")
    run_install "--features=env"
    assert_match(/add :apm/, File.read(File.join(destination_root, "config/initializers/bro_hub.rb")))
  end

  test "in a terminal, features are asked one by one; empty answers take the default" do
    answers = { "env" => "n", "safe" => "", "cache" => "y", "apm" => "" }
    gen = interactive_generator { |question| answers.fetch(question[/Turn on (\w+)\?/, 1]) }
    assert_equal %i[ safe cache apm ].sort, gen.send(:features).sort
  end

  test "in a terminal, migrating is asked and defaults to yes" do
    assert interactive_generator { "" }.send(:migrate?)
    assert interactive_generator { "n" }.send(:migrate?) == false
    assert_equal false, interactive_generator { flunk }.tap { |g| g.options = g.options.merge(migrate: false) }.send(:migrate?)
  end

  private
    # A generator that believes it has a terminal and answers every question through the block.
    def interactive_generator(&answer)
      @generator = nil
      gen = generator([], [], destination_root: destination_root)
      gen.define_singleton_method(:interactive?) { true }
      gen.define_singleton_method(:ask) { |question, *| answer.call(question) }
      gen
    end

    # Runs the generated initializer against a fresh configuration, leaving the global one untouched.
    def evaluate_initializer
      config = BroHub::Configuration.new
      source = File.read(File.join(destination_root, "config/initializers/bro_hub.rb"))
      BroHub.singleton_class.alias_method :__configure, :configure
      BroHub.define_singleton_method(:configure) { |&block| block.call(config) }
      begin
        eval(source, TOPLEVEL_BINDING, "bro_hub.rb") # rubocop:disable Security/Eval
      ensure
        BroHub.singleton_class.alias_method :configure, :__configure
        BroHub.singleton_class.remove_method :__configure
      end
      config
    end

    def run_install(*args)
      @generator = nil # Rails::Generators::TestCase memoizes it, and a used generator won't run its steps twice
      capture(:stdout) { generator([], args, destination_root: destination_root).invoke_all }
    end
end
