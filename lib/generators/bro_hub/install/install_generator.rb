require "rails/generators"

module BroHub
  module Generators
    # bin/rails generate bro_hub:install
    #
    # Adds the initializer, copies the migration and mounts the dashboard.
    class InstallGenerator < Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)

      desc "Mounts the BroHub dashboard, adds its initializer and copies its migration."

      DEFAULT_MOUNT_PATH = "/bro_hub"

      class_option :mount_path, type: :string,
        desc: "Where to mount the dashboard (asked interactively when omitted, default #{DEFAULT_MOUNT_PATH})"

      def copy_initializer
        if File.exist?(File.join(destination_root, "config/initializers/bro_hub.rb"))
          say_status :skip, "config/initializers/bro_hub.rb already exists, leaving it alone", :yellow
        else
          copy_file "bro_hub.rb", "config/initializers/bro_hub.rb"
        end
      end

      # BroHub's tables, all in one migration. Copied once: running the installer again skips it.
      def copy_migrations
        rails_command "bro_hub:install:migrations", inline: true
      end

      def mount_engine
        if routes_source.include?("BroHub::Engine")
          say_status :skip, "BroHub::Engine is already mounted", :yellow
        else
          route %(mount BroHub::Engine => "#{mount_path}")
        end
      end

      def next_steps
        say <<~TEXT

          BroHub is installed. Next:
            1. bin/rails db:migrate (creates BroHub's tables)
            2. Check config/initializers/bro_hub.rb (how to find the signed-in user, which features are on)
            3. Visit #{mount_path}. Each feature lives under #{mount_path}/<feature>, the combined audit log under #{mount_path}/audit
        TEXT
      end

      private
        def routes_source
          path = File.join(destination_root, "config/routes.rb")
          File.exist?(path) ? File.read(path) : ""
        end

        def mount_path
          @mount_path ||= begin
            path = options[:mount_path].presence
            path ||= existing_mount_path
            path ||= ask("Where should the dashboard be mounted?", default: DEFAULT_MOUNT_PATH) if $stdin.tty?
            path = path.to_s.strip.presence || DEFAULT_MOUNT_PATH
            "/" + path.delete_prefix("/").delete_suffix("/")
          end
        end

        def existing_mount_path
          routes_source[/mount BroHub::Engine => "([^"]+)"/, 1]
        end
    end
  end
end
