require "irb"
require "reline"
require "set"
require "socket"

module BroHub
  # The safe feature (was SafeBro): audited, guarded Rails console access.
  #
  # * Every console session is recorded: who, why, and every command (encrypted at rest).
  # * Sensitive data (encrypted attributes, credentials, ENV secrets, protected systems) is
  #   locked until the person runs unlock! and explains why. Everything done while unlocked
  #   is linked to that justification.
  # * Commands are checked before they run: forbidden ones are blocked, suspicious ones flagged.
  # * The audit trail is guarded from what's typed at the console (not tamper-proof: see the README).
  # * Reviewers go through sessions in the hub, under <mount>/safe.
  #
  # Access from the console is a deterrent plus an audit trail, not a sandbox. See the README.
  module Safe
    # The sidebar items of this feature's section, relative to <mount>/safe.
    SIDEBAR_ITEMS = [
      { label: "Sessions", path: "/", match: %r{\A/(sessions(/|\z)|\z)}, badge: -> { BroHub::Safe::Session.review_pending.count } },
      { label: "Flagged commands", path: "/flagged" },
      { label: "Unlocks", path: "/unlocks" },
      { label: "Rules", path: "/rules" }
    ].freeze

    class << self
      attr_accessor :debug

      def config
        BroHub.config.safe
      end

      def enabled?
        config.enabled?
      end

      # The collaborators are created on first use and then shared.
      def supervisor = @supervisor ||= Supervisor.new
      def shield = @shield ||= Shield.new
      def executor = @executor ||= Executor.new
      def recorder = @recorder ||= Recorder.new
      def validator = @validator ||= Validator.new(config)

      # For code that exposes sensitive things (e.g. a credentials reveal): call this first.
      # Raises ProtectedResource when running under a console command while the resource is
      # locked. With `locations:` (caller_locations) it only raises for calls made directly
      # from what the person typed.
      def guard!(resource, detail = nil, locations: nil)
        return unless executor.executing_user_command? && shield.protects?(resource)
        return if locations && !executor.from_console?(locations)

        stop!(ProtectedResource.new(resource, detail))
      end

      # Raises the error after flagging the command being run, so a command that rescues it is still flagged.
      def stop!(error)
        executor.report(error)
        raise error
      end

      # Is this one of BroHub's own objects (a class or module, a guard, the configuration or a value in it)?
      # Changing one from the console is tampering.
      def protected_object?(object)
        object = object.attached_object if object.is_a?(Class) && object.singleton_class?
        owner = object.is_a?(Module) ? object : object.class
        owner.name.to_s.start_with?("BroHub") || Guards.built.any? { |guard| guard.equal?(object) } ||
          config.protected_values.any? { |value| value.equal?(object) }
      end

      # Subscribe with ActiveSupport::Notifications.subscribe(/\.bro_hub_safe\z/) to alert people.
      # Events: session_started, unlocked, command_flagged, session_flagged.
      def notify(event, **payload)
        ActiveSupport::Notifications.instrument("#{event}.bro_hub_safe", payload)
      rescue => error
        Rails.logger&.error("BroHub::Safe: notification #{event} failed: #{error.class}: #{error.message}")
      end

      # Freezes the configuration, this feature's own classes, this module and BroHub itself so they can't be
      # monkey patched, or have a collaborator swapped for a fake, from a console. BroHub can be reached without
      # typing its name (Rails::Engine.subclasses...module_parent), so freezing only the classes isn't enough.
      #
      # A frozen module can't take new constants or instance variables, so everything is loaded and built first:
      # consoles don't eager load, and an autoload into a frozen namespace fails.
      # Once frozen, reload! and BroHub::Safe.debug= don't work in that console (freeze_internals: false turns it off).
      def lock_down!
        load_everything_before_freezing
        config.lock_down!
        # Every module prepended into Ruby, Rails or IRB too: otherwise remove_method on one takes the guard out.
        [ Executor, Shield, Recorder, Supervisor, Validator, Validator::Validation, *Validator::VALIDATIONS,
          ParsedCommand, Terminal, Commands::Unlock, Commands::Lock, Guards::Guarded, Guards::SqlGuard,
          Guards::EnvGuard, Guards::EnvGuard::Guard, Guards::FileGuard, Guards::MethodGuard, Guards::ConstGuard,
          Guards::ConstGuard::Lookup, Guards::ConstGuard::StringLookup, Guards::CredentialsGuard,
          Guards::CredentialsGuard::Inspect, Guards::IrbContext, Guards::NetworkGuard, Guards::NetworkGuard::Connect,
          Guards::NetworkGuard::Writes, Guards::NetworkGuard::SocketConnect, Cipher, Cipher::Raw,
          *Guards.built, Guards.built, Guards ].each(&:freeze)
        [ BroHub.config.env, BroHub.config.cache, BroHub.config.apm, BroHub.config, self, BroHub ].each(&:freeze)
      end

      private
        def load_everything_before_freezing
          Rails.autoloaders.main.eager_load_namespace(BroHub) if defined?(Rails) && Rails.respond_to?(:autoloaders)
          %i[ supervisor shield executor recorder validator ].each { |name| public_send(name) }
          # Memoized now: their modules are frozen below.
          Guards::NetworkGuard.send(:targets)
          Cipher.send(:encryptor) if defined?(Rails) && Rails.application
          %i[ safe env cache apm ].each { |key| BroHub.config.public_send(key) }
          %i[ registry skull_data_uri styles ].each { |name| BroHub.public_send(name) }
        end
    end
  end
end

require "bro_hub/safe/errors"
require "bro_hub/safe/configuration"
require "bro_hub/safe/cipher"
require "bro_hub/safe/parsed_command"
require "bro_hub/safe/validator"
require "bro_hub/safe/terminal"
require "bro_hub/safe/trail"
require "bro_hub/safe/recorder"
require "bro_hub/safe/executor"
require "bro_hub/safe/guards/guarded"
require "bro_hub/safe/guards/sql_guard"
require "bro_hub/safe/guards/network_guard"
require "bro_hub/safe/guards/credentials_guard"
require "bro_hub/safe/guards/env_guard"
require "bro_hub/safe/guards/file_guard"
require "bro_hub/safe/guards/method_guard"
require "bro_hub/safe/guards/const_guard"
require "bro_hub/safe/guards/irb_context"
require "bro_hub/safe/commands"
require "bro_hub/safe/shield"
require "bro_hub/safe/supervisor"
