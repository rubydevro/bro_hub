require "bro_hub/apm/configuration"

module BroHub
  # The apm feature (was DeadBroHub): DeadBro's performance data, read through its API and shown in the hub.
  #
  # lib/bro_hub/apm/api.rb and local_status.rb reference ::DeadBro, so they are loaded only by
  # BroHub::Engine.check_dependencies!, after "dead_bro" itself loaded. Nothing else in the gem (or under app/)
  # touches ::DeadBro at load time.
  module Apm
    # The sidebar items of this feature's section, relative to <mount>/apm. Showing an item is navigation only:
    # every controller authorizes each request.
    SIDEBAR_ITEMS = [
      { label: "Overview", path: "/" },
      { label: "Endpoints", path: "/endpoints" },
      { label: "Errors", path: "/errors", match: %r{\A/errors} },
      { label: "SQL queries", path: "/queries" },
      { label: "Findings", path: "/findings" },
      { label: "Deploys", path: "/deploys" },
      { label: "Status", path: "/status" }
    ].freeze

    class << self
      def api
        Api.new(BroHub.config.apm)
      end
    end
  end
end
