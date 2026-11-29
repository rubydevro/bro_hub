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

      class_option :features, type: :string,
        desc: "Comma separated features to turn on: #{BroHub::FEATURES.keys.join(", ")} " \
              "(asked one by one when omitted in a terminal; otherwise env, safe, cache, plus apm when the dead_bro gem is installed)"

      class_option :migrate, type: :boolean,
        desc: "Run bin/rails db:migrate after copying the migration (asked in a terminal when omitted)"

      def copy_initializer
        path = File.join(destination_root, "config/initializers/bro_hub.rb")
        if File.exist?(path)
          say_status :skip, "config/initializers/bro_hub.rb already exists, leaving it alone", :yellow
          # An initializer from bro_hub 0.2.0 has no features line: every feature is off until it gets one.
          unless File.read(path).match?(/^\s*config\.features\s*=/)
            @features_line_missing = true
            say_status :warning, "config/initializers/bro_hub.rb has no config.features line, so no feature is on. " \
                                 "Add it inside BroHub.configure: #{features_line}", :red
          end
        else
          template "bro_hub.rb.tt", "config/initializers/bro_hub.rb"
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

      def migrate
        rails_command "db:migrate", inline: true if migrate?
      end

      def next_steps
        steps = []
        steps << "bin/rails db:migrate (creates BroHub's tables)" unless migrate?
        if @features_line_missing
          steps << "Add #{features_line} to config/initializers/bro_hub.rb: until then no feature is on and their pages don't exist"
        else
          steps << "Check config/initializers/bro_hub.rb (which features are on, who may use each)"
        end
        if features.any? && !@features_line_missing
          urls = features.map { |key| "#{mount_path}/#{key}" } + [ "#{mount_path}/audit (every feature's audit log)" ]
          steps << "Visit #{urls.join(", ")}"
        end
        lines = steps.each_with_index.map { |step, index| "  #{index + 1}. #{step}" }
        lines.insert(0, "  (db:migrate was not run: no --migrate, and nothing to answer the question.)") if !migrate? && options[:migrate].nil? && !interactive?
        if features.empty?
          lines << "  Note: no feature is enabled (config.features is empty). Add any of #{BroHub::FEATURES.keys.join(", ")} to turn one on."
        end
        say "\nBroHub is installed. Next:\n#{lines.join("\n")}\n"
      end

      private
        def interactive?
          $stdin.tty?
        end

        def features
          @features ||= begin
            raw = options[:features]
            chosen = if raw.nil?
              interactive? ? ask_features : default_features
            else
              raise Thor::Error, "--features needs at least one of: #{BroHub::FEATURES.keys.join(", ")}." if raw.strip.empty?
              raw.split(",").map { |key| key.strip.to_sym }
            end
            unknown = chosen - BroHub::FEATURES.keys
            raise Thor::Error, "Unknown feature #{unknown.first}. Choose from #{BroHub::FEATURES.keys.join(", ")}." if unknown.any?
            chosen.uniq
          end
        end

        def features_line
          "config.features = %i[ #{features.join(" ")} ]"
        end

        def default_features
          %i[ env safe cache ] + (Gem.loaded_specs["dead_bro"] ? %i[ apm ] : [])
        end

        def ask_features
          BroHub::FEATURES.keys.select do |key|
            confirm "Turn on #{key}?", default: default_features.include?(key)
          end
        end

        def migrate?
          return @migrate if defined?(@migrate)
          @migrate = options[:migrate]
          @migrate = ask_migrate if @migrate.nil? && interactive?
          @migrate = false if @migrate.nil?
          @migrate
        end

        def ask_migrate
          confirm "Run bin/rails db:migrate now?", default: true
        end

        # A yes/no question; an empty answer takes the default.
        def confirm(question, default:)
          answer = ask("#{question} (#{default ? "Y/n" : "y/N"})").to_s.strip.downcase
          answer.empty? ? default : answer.start_with?("y")
        end

        # A line of the initializer: live when the feature is on, commented out when it is off.
        def feature_line(key, line)
          features.include?(key) ? "  #{line}" : "  # #{line}"
        end

        def routes_source
          path = File.join(destination_root, "config/routes.rb")
          File.exist?(path) ? File.read(path) : ""
        end

        def mount_path
          @mount_path ||= begin
            path = options[:mount_path].presence
            path ||= existing_mount_path
            path ||= ask("Where should the dashboard be mounted?", default: DEFAULT_MOUNT_PATH) if interactive?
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
