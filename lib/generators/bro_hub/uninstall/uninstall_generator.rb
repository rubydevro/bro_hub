require "rails/generators"
require "rails/generators/active_record"

module BroHub
  module Generators
    # bin/rails generate bro_hub:uninstall
    #
    # Writes a migration that drops BroHub's tables, removes the initializer and unmounts the dashboard.
    class UninstallGenerator < Rails::Generators::Base
      include Rails::Generators::Migration

      source_root File.expand_path("templates", __dir__)

      desc "Writes a migration dropping BroHub's tables, removes its initializer and unmounts the dashboard."

      WARNING = "This deletes BroHub's audit history and console sessions when the migration runs."

      class_option :force, type: :boolean, default: false, desc: "Skip the confirmation"

      def self.next_migration_number(dirname)
        ActiveRecord::Generators::Base.next_migration_number(dirname)
      end

      def confirm_uninstall
        say WARNING, :red
        return if options[:force] || options[:pretend]

        raise Thor::Error, "Not a terminal, so nothing was changed. Run again with --force to uninstall." unless interactive?
        raise Thor::Error, "Aborted, nothing was changed." unless ask("Continue? (y/N)").to_s.strip.downcase.start_with?("y")
      end

      def copy_drop_migration
        migration_template "drop_bro_hub_tables.rb.tt", "db/migrate/drop_bro_hub_tables.rb"
      end

      def remove_initializer
        remove_file "config/initializers/bro_hub.rb"
      end

      def remove_mount
        path = File.join(destination_root, "config/routes.rb")
        return unless File.exist?(path)

        gsub_file "config/routes.rb", /^[ \t]*mount BroHub::Engine => .*\n/, ""
      end

      def next_steps
        say "\nNow run bin/rails db:migrate, then remove gem \"bro_hub\" from your Gemfile.\n"
      end

      private
        def interactive?
          $stdin.tty?
        end
    end
  end
end
