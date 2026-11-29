require "bro_hub"

module BroHub
  # For the test suites of Bro gems (and apps): creates BroHub's tables in the test database.
  #
  #   # test_helper.rb, after loading the Rails environment
  #   require "bro_hub/testing"
  #   BroHub::Testing.load_schema
  module Testing
    MIGRATION = File.expand_path("../../db/migrate/20261129000000_create_bro_hub_tables.rb", __dir__)

    # What BroHub's installer would have run (`rails_command`), once record_rails_commands is on.
    RAILS_COMMANDS = []

    module RecordRailsCommands
      def rails_command(command, *)
        RAILS_COMMANDS << command
      end
    end

    module_function

    # For generator tests: BroHub's installer copies its migration with `bin/rails`, which an empty test app
    # doesn't have. Call this once and read what it would have run from BroHub::Testing::RAILS_COMMANDS.
    def record_rails_commands
      require "generators/bro_hub/install/install_generator"
      generator = BroHub::Generators::InstallGenerator
      generator.prepend(RecordRailsCommands) unless generator < RecordRailsCommands
      RAILS_COMMANDS
    end

    # Turns the given features on for the block, redrawing routes and the sidebar, then puts the previous
    # setting back.
    def with_features(*keys)
      previous = BroHub.config.features
      BroHub.config.features = keys.flatten
      BroHub.register_feature_sections!
      Rails.application.reload_routes!
      yield
    ensure
      BroHub.config.features = previous
      BroHub.register_feature_sections!
      Rails.application.reload_routes!
    end

    TABLES = %i[bro_hub_console_reviews bro_hub_console_commands bro_hub_console_unlocks bro_hub_console_sessions
                bro_hub_audit_events].freeze

    # Always rebuilds the tables, so a stale one from an older version can't linger.
    def load_schema
      verbose = ActiveRecord::Migration.verbose
      load MIGRATION unless defined?(::CreateBroHubTables)
      ActiveRecord::Migration.verbose = false
      connection = ActiveRecord::Base.connection
      TABLES.each { |table| connection.drop_table(table, if_exists: true) }
      ::CreateBroHubTables.new.migrate(:up)
      BroHub::AuditEvent.reset_column_information
    ensure
      ActiveRecord::Migration.verbose = verbose
    end
  end
end
