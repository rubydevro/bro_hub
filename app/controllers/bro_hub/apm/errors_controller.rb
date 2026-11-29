module BroHub::Apm
  class ErrorsController < ApplicationController
    PER_PAGE = 25

    def index
      @offset = [ params[:offset].to_i, 0 ].max
      @data = apm_fetch { apm_api.errors(offset: @offset, limit: PER_PAGE) }
    end

    def show
      @error_issue = apm_fetch { apm_api.error(params[:id]) }
      render :not_found, status: :not_found if @error&.kind == :not_found
    end
  end
end
