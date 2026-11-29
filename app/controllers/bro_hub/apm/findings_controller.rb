module BroHub::Apm
  class FindingsController < ApplicationController
    def index
      @filters = apm_params(:status)
      @data = apm_fetch { apm_api.findings(@filters) }
    end
  end
end
