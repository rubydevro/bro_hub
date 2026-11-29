module BroHub::Safe
  # Schedule this (daily is plenty) to enforce BroHub.config.safe.retention.
  class PurgeJob < ActiveJob::Base
    queue_as :default

    def perform
      BroHub::Safe::Session.purge!
    end
  end
end
