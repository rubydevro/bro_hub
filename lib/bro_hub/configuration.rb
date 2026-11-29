module BroHub
  class Configuration
    # Controller the shell's own pages inherit from, so the host's authentication runs.
    attr_accessor :parent_controller

    # ->(controller) { the signed-in user, or nil }. The default calls `current_user` when the controller has it,
    # and otherwise falls back to `Current.user` (what the Rails 8 authentication generator sets up).
    attr_accessor :current_user

    # ->(user) { text shown at the top right }
    attr_accessor :user_label

    # Refuse the shell's own pages over plain HTTP. Each Bro gem decides this for its own pages.
    attr_accessor :require_ssl

    attr_accessor :brand_name, :brand_url

    # Which opt-in features are on: any of :safe, :env, :apm, :cache. Default none.
    attr_reader :features

    def features=(keys)
      keys = Array(keys).map { |key| key.to_s.to_sym }
      unknown = keys.find { |key| !FEATURES.key?(key) }
      if unknown
        raise ArgumentError, "Unknown BroHub feature #{unknown.inspect}. Choose from #{FEATURES.keys.map(&:inspect).join(", ")}."
      end
      @features = keys.uniq
    end

    # Each feature's own settings: BroHub.config.safe.can_audit = ->(user) { user.admin? }
    def safe = @safe ||= BroHub::Safe::Configuration.new
    def env = @env ||= BroHub::Env::Configuration.new
    def apm = @apm ||= BroHub::Apm::Configuration.new
    def cache = @cache ||= BroHub::Cache::Configuration.new

    def initialize
      @parent_controller = "::ApplicationController"
      @current_user = ->(controller) do
        if controller.respond_to?(:current_user, true)
          controller.send(:current_user)
        elsif defined?(::Current) && ::Current.respond_to?(:user)
          ::Current.user
        end
      end
      @user_label = ->(user) { user.try(:email) || user.try(:email_address) || user.try(:name) || user.to_s }
      @require_ssl = defined?(Rails) && Rails.respond_to?(:env) ? Rails.env.production? : false
      @brand_name = "DeadBro"
      @brand_url = "https://www.deadbro.com"
      @features = []
    end
  end
end
