require "bro_hub/safe/encrypted_type"

module BroHub::Safe
  # A reviewer's verdict on a session. Reviews are append-only: reviewing again adds a new row,
  # so the history of who decided what is kept.
  class Review < BroHub::ApplicationRecord
    self.table_name = "bro_hub_console_reviews"

    belongs_to :session

    enum :status, { approved: 1, flagged: 2 }

    attribute :notes, BroHub::Safe::EncryptedType.new

    validates :reviewer, presence: true
    validates :notes, presence: true, if: :flagged?

    after_create { session.update!(review_status: status) }
    after_create { Trail.record(:session_reviewed, session: session, user: reviewer, status: status, session_user: session.username) }
    after_create { BroHub::Safe.notify(:session_flagged, session: session, reviewer: reviewer, notes: notes) if flagged? }
  end
end
