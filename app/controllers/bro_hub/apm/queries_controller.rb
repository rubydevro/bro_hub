module BroHub::Apm
  class QueriesController < ApplicationController
    PER_PAGE = 25

    def index
      @filters = apm_params(:window, :sort, :search)
      @offset = [ params[:offset].to_i, 0 ].max
      @data = apm_fetch { apm_api.queries(@filters.merge(offset: @offset, limit: PER_PAGE)) }
    end
  end
end
