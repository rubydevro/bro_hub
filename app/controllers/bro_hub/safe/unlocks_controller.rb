module BroHub::Safe
  # Every time someone unlocked sensitive data, with the reason they gave.
  class UnlocksController < ApplicationController
    PER_PAGE = BroHub::Safe::ApplicationHelper::PER_PAGE

    def index
      @page = [ params[:page].to_i, 0 ].max
      @total = Unlock.count
      @unlocks = Unlock.includes(:session).order(started_at: :desc, id: :desc).limit(PER_PAGE).offset(@page * PER_PAGE)
      @command_counts = Command.where(unlock_id: @unlocks.map(&:id)).group(:unlock_id).count
      @open_total = Unlock.where(ended_at: nil).count
    end
  end
end
