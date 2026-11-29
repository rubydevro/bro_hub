require "test_helper"
require "generators/bro_hub/uninstall/uninstall_generator"

class BroHub::Generators::UninstallGeneratorTest < Rails::Generators::TestCase
  tests BroHub::Generators::UninstallGenerator
  destination File.expand_path("../../tmp/uninstall_generator_test", __dir__)

  WARNING = "This deletes BroHub's audit history and console sessions when the migration runs."

  setup do
    prepare_destination
    FileUtils.mkdir_p File.join(destination_root, "config/initializers")
    File.write(File.join(destination_root, "config/initializers/bro_hub.rb"), "BroHub.configure { }\n")
    File.write(File.join(destination_root, "config/routes.rb"),
      "Rails.application.routes.draw do\n  root \"home#index\"\n  mount BroHub::Engine => \"/ops/bro\"\n  get \"up\" => \"health#show\"\nend\n")
  end

  test "writes the drop migration, removes the initializer and the mount" do
    output = run_uninstall "--force"
    assert_migration "db/migrate/drop_bro_hub_tables.rb", /drop_table :bro_hub_console_commands/
    assert_no_file "config/initializers/bro_hub.rb"
    assert_file "config/routes.rb" do |content|
      assert_no_match(/BroHub::Engine/, content)
      assert_includes content, %(root "home#index")
      assert_includes content, %(get "up")
    end
    assert_includes output, WARNING
  end

  test "drops children first" do
    run_uninstall "--force"
    assert_migration "db/migrate/drop_bro_hub_tables.rb" do |content|
      order = %w[commands reviews unlocks sessions].map { |name| content.index("drop_table :bro_hub_console_#{name}") }
      assert_equal order.sort, order
      assert_operator content.index("drop_table :bro_hub_audit_events"), :>, order.last
    end
  end

  test "answering yes proceeds" do
    run_uninstall answer: "y"
    assert_migration "db/migrate/drop_bro_hub_tables.rb"
    assert_no_file "config/initializers/bro_hub.rb"
  end

  test "answering no (or nothing) changes nothing" do
    [ "n", "" ].each do |answer|
      error = assert_raises(Thor::Error) { run_uninstall answer: answer }
      assert_match(/Aborted/, error.message)
      assert_no_migration "db/migrate/drop_bro_hub_tables.rb"
      assert_file "config/initializers/bro_hub.rb"
      assert_file "config/routes.rb", /BroHub::Engine/
    end
  end

  test "without a terminal and without --force it aborts and changes nothing" do
    error = assert_raises(Thor::Error) { run_uninstall }
    assert_match(/--force/, error.message)
    assert_no_migration "db/migrate/drop_bro_hub_tables.rb"
    assert_file "config/initializers/bro_hub.rb"
    assert_file "config/routes.rb", /BroHub::Engine/
  end

  test "the generated migration holds no absolute path and requires the gem only inside down" do
    run_uninstall "--force"
    content = File.read(Dir[File.join(destination_root, "db/migrate/*_drop_bro_hub_tables.rb")].first)
    assert_no_match(%r{["']/[^"']*/}, content)
    assert_includes content, "require BroHub::Schema::MIGRATION"
    before_down, in_down = content.split("def down", 2)
    assert_no_match(/\brequire\b/, before_down)
    assert_match(/\brequire BroHub::Schema::MIGRATION/, in_down)
  end

  test "pretend skips the confirmation" do
    assert_nothing_raised { run_uninstall "--pretend" }
    assert_file "config/initializers/bro_hub.rb"
  end

  test "the generated migration drops the tables up and recreates them empty down" do
    run_uninstall "--force"
    path = Dir[File.join(destination_root, "db/migrate/*_drop_bro_hub_tables.rb")].first
    load path
    migration = DropBroHubTables.new
    verbose = ActiveRecord::Migration.verbose
    ActiveRecord::Migration.verbose = false
    begin
      migration.migrate(:up)
      assert_equal 5, BroHub::Schema.missing.size
      migration.migrate(:down)
      assert_equal [], BroHub::Schema.missing
    ensure
      ActiveRecord::Migration.verbose = verbose
      Object.send(:remove_const, :DropBroHubTables)
      BroHub::Testing.load_schema
    end
  end

  private
    # answer: nil leaves interactive? false (no terminal); a string simulates a terminal and that reply.
    def run_uninstall(*args, answer: nil)
      @generator = nil
      instance = generator([], args, destination_root: destination_root)
      if answer
        instance.define_singleton_method(:interactive?) { true }
        instance.define_singleton_method(:ask) { |*| answer }
      else
        instance.define_singleton_method(:interactive?) { false }
      end
      capture(:stdout) { instance.invoke_all }
    end
end
