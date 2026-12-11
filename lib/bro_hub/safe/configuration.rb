module BroHub::Safe
  # BroHub.config.safe. Who is signed in, how they are labelled, the parent controller and whether SSL is required
  # are BroHub.config's.
  class Configuration
    # --- Where it runs -------------------------------------------------------------------

    # The safe feature only acts on consoles started in these environments. Override with `enabled`.
    attr_accessor :protected_environments

    # true/false to force it on or off regardless of the environment.
    attr_accessor :enabled

    # Also record `rails runner` invocations as sessions.
    attr_accessor :audit_runner

    # --- Who is using the console --------------------------------------------------------

    # -> { "name" } The identity of the person at the console. Trust this only as much as the
    # layer that sets it (e.g. SSH `environment=` in authorized_keys is trustworthy, `SetEnv`
    # from the client is not).
    attr_accessor :username_resolver

    # Ask on the terminal when the resolver returns nothing (otherwise the console refuses to start).
    attr_accessor :ask_for_username_if_empty

    # -> { "203.0.113.7" } Where the person connected from, stored with each session. The default reads
    # CONSOLE_CLIENT_IP (set it where you trust it, e.g. your console wrapper from $SSH_CLIENT), then
    # SSH_CLIENT / SSH_CONNECTION. Values that aren't an IP address are ignored.
    attr_accessor :client_ip_resolver

    # -> { "SHA256:..." } The fingerprint of the SSH key the person logged in with, stored with each session next
    # to the name, so a reviewer can see which key was really used. The default reads CONSOLE_SSH_KEY_FINGERPRINT
    # (set it in your console wrapper, e.g. from the file sshd names in $SSH_USER_AUTH with ExposeAuthInfo on).
    # Values that don't look like an OpenSSH fingerprint are ignored.
    attr_accessor :ssh_key_fingerprint_resolver

    # --- What is protected ---------------------------------------------------------------

    # Which resources need unlock! (see Shield::RESOURCES).
    attr_accessor :protected_resources

    # URLs (https://host:port, redis://host:port, host:port) that can't be reached while locked.
    attr_accessor :protected_urls

    # ENV names that can't be read while locked (matched against the variable name).
    attr_accessor :protected_env_patterns

    # Files that can't be read from the console while locked.
    attr_accessor :protected_file_patterns

    # --- Guardrails ----------------------------------------------------------------------

    # Classes/modules the console may not reopen (class Foo / module Foo / Foo.class_eval...).
    attr_accessor :forbidden_reopening

    # Constants the console may not reference. :always, or only while :locked.
    attr_accessor :forbidden_constants

    # "Owner#instance_method" or "Owner.singleton_method" that can't be called from the console. Blocked by name
    # before the command runs, and at runtime.
    attr_accessor :forbidden_methods

    # Like forbidden_methods, but only blocked at runtime, when called straight from the console: for names other
    # methods share (YAML.load, JSON.load and Marshal.load stay usable while Kernel#load doesn't).
    attr_accessor :runtime_only_methods

    # Commands containing one of these are allowed but recorded as suspicious.
    attr_accessor :suspicious_terms

    # Freeze the safe feature's own classes once installed so they can't be monkey patched.
    attr_accessor :freeze_internals

    # --- Storage and review --------------------------------------------------------------

    # Keep sessions this long, nil to keep forever (see BroHub::Safe::PurgeJob / bro_hub:safe:purge).
    attr_accessor :retention

    # Don't purge sessions a reviewer flagged.
    attr_accessor :keep_flagged

    # 32 bytes (or a ->{ } returning them) used to encrypt recorded commands. Defaults to a key
    # derived from the app's secret_key_base.
    attr_accessor :encryption_key

    # ->(user) { true/false } may this user review sessions in the UI?
    attr_accessor :can_audit

    # May a reviewer approve their own sessions? (compared by console_username vs session username)
    attr_accessor :allow_self_audit

    # ->(user) { "name" } The name this hub user goes by at the console (what username_resolver returns for them), so
    # nobody reviews their own sessions. Defaults to BroHub.config.user_label, which usually is an email while
    # CONSOLE_USER is a login name: map it, or self review isn't prevented (the Rules page warns about it).
    attr_accessor :console_username

    DEFAULT_CONSOLE_USERNAME = ->(user) { BroHub.config.user_label.call(user) }

    # Texts shown in the console.
    attr_accessor :welcome_message, :unlock_prompt, :unlocked_message, :locked_message

    def initialize
      @protected_environments = %w[ production ]
      @enabled = nil
      @audit_runner = false

      @username_resolver = -> { ENV["CONSOLE_USER"] }
      @ask_for_username_if_empty = false
      @client_ip_resolver = -> { ENV["CONSOLE_CLIENT_IP"].presence || ENV["SSH_CLIENT"].to_s.split.first || ENV["SSH_CONNECTION"].to_s.split.first }
      @ssh_key_fingerprint_resolver = -> { ENV["CONSOLE_SSH_KEY_FINGERPRINT"] }

      @protected_resources = %i[ encrypted_data credentials env files network ]
      @protected_urls = []
      @protected_env_patterns = [ /SECRET/i, /TOKEN/i, /PASSWORD/i, /PASSPHRASE/i, /CREDENTIAL/i, /API_?KEY/i, /PRIVATE/i, /MASTER_?KEY/i, /DATABASE_URL/i, /\A[A-Z_]*KEY\z/ ]
      @protected_file_patterns = [ %r{config/master\.key\z}, %r{config/credentials/.+\.key\z}, %r{(\A|/)\.env(\.[^/]+)?\z} ]

      @forbidden_reopening = %w[ ActiveRecord ApplicationRecord BroHub IRB ]
      @forbidden_constants = {
        always: %w[ BroHub IRB ObjectSpace ],
        locked: %w[ ActiveRecord::Encryption Open3 PTY Fiddle ]
      }
      @forbidden_methods = %w[
        Kernel#eval Kernel.eval BasicObject#instance_eval BasicObject#instance_exec
        Module#class_eval Module#module_eval Module#class_exec Module#module_exec
        Kernel#system Kernel#exec Kernel#spawn Kernel#` Kernel#fork
        Kernel.system Kernel.exec Kernel.spawn Kernel.` Kernel.fork
        Process.spawn Process.exec Process.fork IO.popen
        Binding#eval
        Method#super_method UnboundMethod#super_method
      ]
      @runtime_only_methods = %w[ Kernel#load Kernel.load ]
      @suspicious_terms = %w[
        secret credentials master.key ENV bro_hub BroHub raw_connection
        instance_variable_set instance_variable_get define_singleton_method module_parent
      ]
      @freeze_internals = true

      @retention = 90.days
      @keep_flagged = true
      @encryption_key = nil

      @can_audit = ->(_user) { false }
      @allow_self_audit = false
      @console_username = DEFAULT_CONSOLE_USERNAME

      @welcome_message = "You have access to production data here. That's a big deal. Everything you type is recorded and " \
                         "reviewed. Be careful, be brief, and don't look at data you don't need."
      @unlock_prompt = "Before you access sensitive data (encrypted attributes, credentials, ENV, protected systems), " \
                       "say why and where we can find the consent or ticket that covers it."
      @unlocked_message = "Unlocked. We pay extra close attention to everything you do now. Type lock! to protect it again."
      @locked_message = "Locked again. When we review, we may reach out about what you did while unlocked."
    end

    def enabled?
      return enabled unless enabled.nil?

      protected_environments.map(&:to_s).include?(Rails.env.to_s)
    end

    # May this person see the section at all: only reviewers.
    def allows_any?(user)
      return false unless user

      !!can_audit.call(user)
    end

    # Who may see this feature's rows in the hub's audit log.
    def audit_visible?(user)
      allows_any?(user)
    end

    # Has console_username been set to something other than the default?
    def console_username_mapped?
      !console_username.equal?(DEFAULT_CONSOLE_USERNAME)
    end

    # Self review is off but can't be enforced: console names aren't mapped to hub users.
    def self_review_unguarded?
      !allow_self_audit && !console_username_mapped?
    end

    def protected_env_name?(name)
      protected_env_patterns.any? { |pattern| pattern.match?(name.to_s) }
    end

    # Freezes everything so it can't be altered from a console, down to the strings in the lists.
    def lock_down!
      protected_values.each(&:freeze)
      freeze
    end

    # The lists this configuration holds and what is in them: what lock_down! freezes.
    def protected_values
      lists = [ protected_environments, protected_resources, protected_urls, protected_env_patterns, protected_file_patterns,
                forbidden_reopening, forbidden_methods, runtime_only_methods, suspicious_terms, *forbidden_constants.values ]
      lists.flat_map { |list| Array(list) } + lists + [ forbidden_constants ]
    end
  end
end
