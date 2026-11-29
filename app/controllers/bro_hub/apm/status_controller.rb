module BroHub::Apm
  class StatusController < ApplicationController
    # Two halves: what the gem has in memory here, and what DeadBro tells it to do.
    def show
      @local = LocalStatus.snapshot
      @remote = apm_fetch { apm_api.settings }
    end
  end
end
