module BroHub::Apm
  class OverviewController < ApplicationController
    def show
      @overview = apm_fetch { apm_api.overview }
    end
  end
end
