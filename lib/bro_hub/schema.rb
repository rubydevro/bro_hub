module BroHub
  # Checks that the migration has run (and is not behind this version of the gem), so a hub page can say
  # "run db:migrate" instead of failing with an error page.
  module Schema
    # The gem's migration, by absolute path, so a host app's migration can load it without BroHub::Testing.
    MIGRATION = File.expand_path("../../db/migrate/20261129000000_create_bro_hub_tables.rb", __dir__)

    EXPECTED = {
      "bro_hub_audit_events" => %w[id source event user_label environment context target count reason ip reference digest
                                   parent_id details created_at],
      "bro_hub_console_sessions" => %w[id username reason source hostname pid client_ip review_status started_at ended_at
                                       created_at updated_at],
      "bro_hub_console_unlocks" => %w[id session_id resources justification started_at ended_at created_at updated_at],
      "bro_hub_console_commands" => %w[id session_id unlock_id statements status flag_reason created_at updated_at],
      "bro_hub_console_reviews" => %w[id session_id reviewer status notes created_at updated_at]
    }.freeze

    module_function

    # "table" for a missing table, "table.column" for a missing column. Empty when the schema is complete.
    def missing
      connection = ActiveRecord::Base.connection
      EXPECTED.flat_map do |table, columns|
        next [ table ] unless connection.table_exists?(table)

        (columns - connection.columns(table).map(&:name)).map { |column| "#{table}.#{column}" }
      end
    rescue ActiveRecord::ActiveRecordError
      [ "database unavailable" ]
    end

    def ready?
      missing.empty?
    end
  end
end
