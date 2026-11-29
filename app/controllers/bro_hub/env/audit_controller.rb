module BroHub::Env
  class AuditController < ApplicationController
    before_action { env_authorize!(:review) }

    def index
      @events = AuditEvent.recent.includes(:deployment, proposal: :deployment).limit(200)
      @live_proposal = AuditEvent.live_proposal
    end
  end
end
