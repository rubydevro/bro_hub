module BroHub::Env
  # Rails reads credentials once, at boot. On boot we look at the credentials file
  # this app is running with and, if it came from an EnvBro proposal, record when
  # that proposal went live.
  module Deployments
    module_function

    # Records a deployment when the running file is not the one the latest deployment row is about: a
    # proposal_deployed row pointing at the matching proposal, or a credentials_deployed row when no proposal
    # matches (a file edited by hand). Rolling back to an earlier file is a new deployment, so it shows as
    # live again. Returns the row created, or nil. Never raises: this runs during boot and must not take
    # the app down (no DB during assets:precompile, migrations not run yet, ...).
    def track
      return unless BroHub.config.env.track_deployments
      return unless AuditEvent.table_exists?

      environment = Environment.current
      return unless environment.ready?

      digest = Environment.digest(environment.current_cipher_text)
      return if AuditEvent.deployments.recent.first&.file_digest == digest

      proposal = AuditEvent.proposals.find_by(file_digest: digest)
      modified = false

      # The file was re-encrypted after review but still carries the proposal's id.
      if proposal.nil?
        token = environment.current_credentials.metadata.to_h["proposal_id"]
        proposal = AuditEvent.proposals.find_by(proposal_token: token) if token.present?
        modified = proposal.present?
      end

      if proposal
        Audit.record(:proposal_deployed, user: "deploy",
          columns: { proposal: proposal, file_digest: digest },
          modified_after_review: modified)
      else
        Audit.record(:credentials_deployed, user: "deploy", columns: { file_digest: digest })
      end
    rescue StandardError => e
      Rails.logger&.warn("[EnvBro] could not check deployed credentials: #{e.class}: #{e.message}")
      nil
    end
  end
end
