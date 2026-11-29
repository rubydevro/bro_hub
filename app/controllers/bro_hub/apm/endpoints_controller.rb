module BroHub::Apm
  class EndpointsController < ApplicationController
    def index
      @filters = apm_params(:window, :sort)
      @data = apm_fetch { apm_api.endpoints(@filters) }
    end
  end
end
