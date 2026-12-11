module BroHub::Safe
  class SessionsController < ApplicationController
    PER_PAGE = BroHub::Safe::ApplicationHelper::PER_PAGE
    STATUSES = %w[ pending approved flagged ].freeze

    helper_method :filter_params

    def index
      @filter = filter_params
      @sessions = filtered_sessions.chronological.limit(PER_PAGE).offset(page * PER_PAGE)
      @total = filtered_sessions.count
      @page = page
      load_counts
    end

    def show
      @session = Session.find(params[:id])
      @commands = @session.commands.includes(:unlock).chronological
      @reviews = @session.reviews.order(:id)
      @can_review_this = safe_can_review?(@session)
      @next_session = filtered_sessions.review_pending.where.not(id: @session.id).chronological.first
      @other_names_for_key = other_names_for_key(@session)
    end

    private
      # One query each, instead of two per row, plus the totals for the page heading.
      def load_counts
        ids = @sessions.map(&:id)
        @unlock_counts = Unlock.where(session_id: ids).group(:session_id).count
        @flag_counts = Command.flagged.where(session_id: ids).group(:session_id).count
        @shared_keys = shared_keys(@sessions.map(&:ssh_key_fingerprint).compact.uniq)
        matching = filtered_sessions.select(:id)
        @unlock_total = Unlock.where(session_id: matching).count
        @flag_total = Command.flagged.where(session_id: matching).count
      end

      # The keys, out of these, that sessions were opened with under more than one name.
      def shared_keys(fingerprints)
        return Set.new if fingerprints.empty?

        Session.where(ssh_key_fingerprint: fingerprints).group(:ssh_key_fingerprint).distinct.count(:username)
          .select { |_fingerprint, names| names > 1 }.keys.to_set
      end

      # Other names this session's key was used under: the name typed doesn't match whose key it is.
      def other_names_for_key(session)
        return [] if session.ssh_key_fingerprint.blank?

        Session.where(ssh_key_fingerprint: session.ssh_key_fingerprint).where.not(username: session.username)
          .distinct.order(:username).limit(5).pluck(:username)
      end

      def filtered_sessions
        scope = Session.all
        scope = scope.where(review_status: filter_params[:status]) if STATUSES.include?(filter_params[:status])
        scope = scope.needing_attention if filter_params[:attention] == "1"
        scope = scope.where(username: filter_params[:username]) if filter_params[:username].present?
        scope = scope.where(ssh_key_fingerprint: filter_params[:ssh_key]) if filter_params[:ssh_key].present?
        scope = scope.on_or_after(parse_date(filter_params[:from]).beginning_of_day) if parse_date(filter_params[:from])
        scope = scope.before(parse_date(filter_params[:to]).end_of_day) if parse_date(filter_params[:to])
        scope
      end

      def filter_params
        @filter_params ||= begin
          permitted = params.permit(:status, :attention, :username, :ssh_key, :from, :to).to_h.symbolize_keys
          permitted[:status] = "pending" unless params.key?(:status)
          permitted.compact_blank
        end
      end

      def page
        [ params[:page].to_i, 0 ].max
      end

      def parse_date(value)
        Date.iso8601(value.to_s) if value.present?
      rescue ArgumentError
        nil
      end
  end
end
