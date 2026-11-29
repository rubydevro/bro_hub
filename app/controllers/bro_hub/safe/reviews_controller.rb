module BroHub::Safe
  class ReviewsController < ApplicationController
    def create
      session = Session.find(params[:session_id])
      unless safe_can_review?(session)
        return redirect_to safe_session_path(session), alert: "You can't review your own session."
      end

      unless Review.statuses.key?(review_params[:status].to_s)
        return redirect_to safe_session_path(session, filter_params), alert: "Choose approve or flag."
      end

      review = session.reviews.new(review_params.merge(reviewer: safe_user_label))
      if review.save
        redirect_to next_path_after(session), notice: "Session ##{session.id} #{review.status}."
      else
        redirect_to safe_session_path(session, filter_params), alert: review.errors.full_messages.to_sentence
      end
    end

    private
      def review_params
        params.require(:review).permit(:status, :notes)
      end

      def filter_params
        params.permit(:attention, :username, :from, :to).to_h.symbolize_keys.merge(status: params[:filter_status]).compact_blank
      end

      # After deciding, move on to the next session still waiting, within the same filter.
      def next_path_after(session)
        scope = Session.review_pending.where.not(id: session.id)
        scope = scope.needing_attention if params[:attention] == "1"
        scope = scope.where(username: params[:username]) if params[:username].present?
        following = scope.chronological.first
        following ? safe_session_path(following, filter_params) : safe_root_path(status: params[:filter_status].presence || "pending")
      end
  end
end
