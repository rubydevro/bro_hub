module BroHub::Safe
  # One console session: who, why, from where, and everything they did.
  class Session < BroHub::ApplicationRecord
    self.table_name = "bro_hub_console_sessions"

    has_many :commands, dependent: :delete_all
    has_many :unlocks, dependent: :delete_all
    has_many :reviews, dependent: :delete_all

    # The latest review decides the status.
    enum :review_status, { pending: 0, approved: 1, flagged: 2 }, prefix: :review

    validates :username, :reason, :started_at, presence: true

    scope :chronological, -> { order(started_at: :desc, id: :desc) }
    scope :on_or_after, ->(time) { where(started_at: time..) }
    scope :before, ->(time) { where(started_at: ...time) }

    # Sessions that deserve a look: someone unlocked sensitive data or a command was flagged.
    scope :needing_attention, -> {
      where(id: Unlock.select(:session_id)).or(where(id: Command.flagged.select(:session_id)))
    }

    # Sessions that nobody has reviewed yet.
    scope :awaiting_review, -> { where(review_status: :pending) }

    class << self
      # Deletes old sessions and everything under them, including their rows in BroHub's audit log. Flagged ones stay
      # unless told otherwise.
      def purge!(older_than: BroHub.config.safe.retention, keep_flagged: BroHub.config.safe.keep_flagged)
        return 0 if older_than.nil?

        scope = where(started_at: ...older_than.ago)
        scope = scope.where.not(review_status: :flagged) if keep_flagged
        purged_ids = scope.find_each.select(&:destroy).map(&:id)
        BroHub::AuditEvent.for_feature(:safe).where(reference: purged_ids.map(&:to_s)).delete_all if purged_ids.any?
        purged_ids.size
      end
    end

    def sensitive?
      unlocks.exists? || commands.flagged.exists?
    end

    def open?
      ended_at.nil?
    end

    def duration
      ((ended_at || Time.current) - started_at).to_i
    end

    def last_review
      reviews.order(:id).last
    end
  end
end
