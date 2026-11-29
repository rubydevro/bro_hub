module BroHub::Apm
  class DeploysController < ApplicationController
    def index
      @data = apm_fetch { apm_api.deploys }
    end
  end
end
