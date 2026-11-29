module BroHub::Safe
  # A window during which the console was unlocked, with the justification given for it.
  class Unlock < BroHub::ApplicationRecord
    self.table_name = "bro_hub_console_unlocks"

    belongs_to :session
    has_many :commands, dependent: :nullify

    validates :justification, :resources, :started_at, presence: true

    def open?
      ended_at.nil?
    end
  end
end
