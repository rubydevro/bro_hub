require "bro_hub/safe/encrypted_type"

module BroHub::Safe
  class Command < BroHub::ApplicationRecord
    self.table_name = "bro_hub_console_commands"

    belongs_to :session
    belongs_to :unlock, optional: true

    attribute :statements, BroHub::Safe::EncryptedType.new

    # executed: ran normally. suspicious: ran, but flagged. blocked: never ran.
    enum :status, { executed: 0, suspicious: 1, blocked: 2 }

    scope :flagged, -> { where(status: [ statuses[:suspicious], statuses[:blocked] ]) }
    scope :chronological, -> { order(:created_at, :id) }

    def flagged?
      suspicious? || blocked?
    end
  end
end
