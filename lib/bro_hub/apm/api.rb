require "net/http"
require "json"

module BroHub::Apm
  # Reads the hub pages' data from DeadBro (/api/v1/hub/*), authenticated with the app's API key.
  # One method per page, so a page fetches only what it shows.
  class Api
    # kind: :not_configured, :unauthorized, :not_found, :unavailable, :network or :bad_response
    class Error < StandardError
      attr_reader :kind

      def initialize(kind, message)
        @kind = kind
        super(message)
      end
    end

    PREFIX = "/api/v1/hub".freeze

    def initialize(config = BroHub.config.apm)
      @config = config
    end

    def overview = get("overview")
    def endpoints(params = {}) = get("endpoints", params)
    def errors(params = {}) = get("errors", params)
    def error(id) = get("errors/#{Integer(id)}")
    def queries(params = {}) = get("queries", params)
    def findings(params = {}) = get("findings", params)
    def deploys(params = {}) = get("deploys", params)
    def settings = get("settings")

    private
      attr_reader :config

      def get(path, params = {})
        raise Error.new(:not_configured, "No DeadBro API key: configure the dead_bro gem first") unless config.api_key

        params = params.to_h.compact_blank
        return request(path, params) unless config.cache_ttl.to_i.positive?

        # Only successful responses are cached: a failure raises out of the block.
        Rails.cache.fetch(cache_key(path, params), expires_in: config.cache_ttl) { request(path, params) }
      end

      def environment
        ::DeadBro.env.to_s
      end

      # The key is hashed in: it must not end up in a cache store or its logs.
      # The environment is part of it: staging and production share a key but not data.
      def cache_key(path, params)
        [ "bro_hub_apm", Digest::SHA256.hexdigest(config.api_key)[0, 16], environment, path, params.sort.to_h.to_query ].join("/")
      end

      def request(path, params)
        uri = URI("#{config.base_url}#{PREFIX}/#{path}")
        uri.query = params.to_query if params.any?

        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == "https"
        http.open_timeout = config.open_timeout
        http.read_timeout = config.read_timeout

        req = Net::HTTP::Get.new(uri)
        req["Authorization"] = "Bearer #{config.api_key}"
        req["Accept"] = "application/json"
        # One API key serves every environment of an app, so say which one this process is.
        req["X-DeadBro-Env"] = environment

        parse(http.request(req))
      rescue Timeout::Error, SocketError, SystemCallError, EOFError, OpenSSL::SSL::SSLError => error
        raise Error.new(:network, "Could not reach DeadBro (#{error.class})")
      end

      def parse(response)
        case response.code.to_i
        when 200 then JSON.parse(response.body)
        when 401 then raise Error.new(:unauthorized, "DeadBro rejected this app's API key")
        when 404 then raise Error.new(:not_found, "Not found")
        when 502, 503, 504 then raise Error.new(:unavailable, "DeadBro is temporarily unavailable")
        else raise Error.new(:bad_response, "Unexpected response from DeadBro (HTTP #{response.code})")
        end
      rescue JSON::ParserError
        raise Error.new(:bad_response, "DeadBro sent a response that is not JSON")
      end
  end
end
