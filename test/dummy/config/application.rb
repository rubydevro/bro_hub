require_relative "boot"

require "rails"
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "action_controller/railtie"
require "action_view/railtie"
require "rails/test_unit/railtie"

Bundler.require(*Rails.groups)

module Dummy
  class Application < Rails::Application
    config.load_defaults Rails::VERSION::STRING.to_f
    config.action_controller.include_all_helpers = false
    config.autoload_lib(ignore: %w[assets tasks])

    # test_helper builds the audit table itself (BroHub::Testing.load_schema).
    config.active_record.maintain_test_schema = false

    # Active Record encryption, to test the safe feature's encrypted_data protection.
    config.active_record.encryption.primary_key = "test-primary-key-for-bro-hub-dummy"
    config.active_record.encryption.deterministic_key = "test-deterministic-key-for-dummy"
    config.active_record.encryption.key_derivation_salt = "test-key-derivation-salt-for-dummy"

    config.secret_key_base = "dummy-secret-key-base-for-bro-hub-tests-0123456789"
  end
end
