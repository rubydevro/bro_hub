require "bro_hub/env/configuration"
require "bro_hub/env/environment"
require "bro_hub/env/encrypted_blob"
require "bro_hub/env/credentials"
require "bro_hub/env/editor"
require "bro_hub/env/differ"
require "bro_hub/env/audit"
require "bro_hub/env/deployments"

module BroHub
  # The env feature (was EnvBro): propose, review and audit changes to the encrypted credentials file.
  module Env
    class Error < StandardError; end
    class DecryptionError < Error; end
    class InvalidChange < Error; end

    # Problems we show to the user instead of raising a 500.
    USER_FACING_ERRORS = [
      Error,
      ActiveSupport::EncryptedFile::MissingKeyError,
      ActiveSupport::EncryptedFile::InvalidKeyLengthError,
      Errno::ENOENT,
      Psych::SyntaxError
    ].freeze

    # The sidebar items of this feature's section, relative to <mount>/env. Review and the audit log need the review
    # permission, so people who may only propose don't see links that answer 403.
    REVIEWERS = ->(user) { BroHub.config.env.allows?(user, :review) }
    SIDEBAR_ITEMS = [
      { label: "Environments", path: "/" },
      { label: "Propose a change", path: "/proposal/new" },
      { label: "Review", path: "/review/new", match: %r{\A/review}, visible_to: REVIEWERS },
      { label: "Audit log", path: "/audit", visible_to: REVIEWERS }
    ].freeze
  end
end
