module BroHub::Env
  class ReviewsController < ApplicationController
    REVEAL_ALL = "*"

    before_action { env_authorize!(:review) }
    before_action(only: :reveal) { env_authorize!(:reveal) }
    before_action :env_require_ready

    def new
    end

    def create
      @proposed_enc = read_upload(:proposed_file) or raise BroHub::Env::Error, "Choose the proposed #{@environment.filename} to review."
      @base_enc = read_upload(:base_file)
      build_diff

      Audit.record(:review_viewed, user: bro_hub_user,
        changed_keys: @differ.changes.map { |e| "#{e.status} #{e.key}" },
        base: @base_enc ? "uploaded" : "deployed")

      @revealed = []
      render :show
    rescue *BroHub::Env::USER_FACING_ERRORS => e
      @error = e.message
      render :new, status: :unprocessable_entity
    end

    # The encrypted files travel back with the form, so the server never stores them.
    def reveal
      @proposed_enc = params[:proposed_enc].to_s
      @base_enc = params[:base_enc].to_s.presence
      [ @proposed_enc, @base_enc ].each { |text| check_size!("The file", text) }
      build_diff

      requested = params[:reveal_key].to_s
      @revealed = requested == REVEAL_ALL ? @differ.changes.map(&:key) : [ requested ] & @differ.entries.map(&:key)

      Audit.record(:values_revealed, user: bro_hub_user, keys: @revealed) if @revealed.any?

      render :show
    rescue *BroHub::Env::USER_FACING_ERRORS => e
      @error = e.message
      render :new, status: :unprocessable_entity
    end

    private
      def build_diff
        base_cipher_text = @base_enc || @environment.current_cipher_text
        @base_digest = Environment.digest(base_cipher_text)
        @differ = Differ.new(@environment.decrypt(base_cipher_text), @environment.decrypt(@proposed_enc))
        @base_status = @differ.base_status(@base_digest)

        token = @differ.proposed_metadata&.fetch("proposal_id", nil)
        @proposal_event = AuditEvent.proposals.includes(:deployment).find_by(proposal_token: token) if token.present?
      end

      # Uploads are limited, and so are the files that travel back with the reveal form: nothing the server
      # decrypts is bigger than max_upload_bytes.
      def check_size!(name, file_or_text)
        return if file_or_text.nil?
        size = file_or_text.respond_to?(:bytesize) ? file_or_text.bytesize : file_or_text.size
        raise BroHub::Env::Error, "#{name} is too large." if size > BroHub.config.env.max_upload_bytes
      end

      def read_upload(name)
        file = params[name]
        return nil if file.blank?
        check_size!(file.original_filename, file)
        file.read.strip
      end
  end
end
