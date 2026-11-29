# Stand-in for the host app's user model.
class User
  # What each role may do. admin may do everything, nobody nothing. The env roles each hold one EnvBro permission;
  # the higher ones (reviewer) pick up the lower ones through BroHub::Env's hierarchy.
  PERMISSIONS = {
    "admin" => :all,
    "auditor" => %i[ audit ],
    "staff" => %i[ review ],
    "viewer" => [],
    "creator" => %i[ create ],
    "updater" => %i[ update ],
    "developer" => %i[ create update destroy ],
    "reviewer" => %i[ review ],
    "nobody" => [],
    # CacheBro roles, one permission each (the higher ones include the lower ones).
    "cache_viewer" => %i[ cache_view_keys ],
    "cache_developer" => %i[ cache_view_keys cache_view_values cache_delete ],
    "cache_lead" => %i[ cache_purge ],
    "cache_flusher" => %i[ cache_flush ],
    "cache_auditor" => %i[ cache_audit ]
  }.freeze
  ROLES = PERMISSIONS.keys.freeze

  attr_reader :role

  def self.for_role(role)
    new(role) if ROLES.include?(role)
  end

  def initialize(role)
    @role = role
  end

  def email
    "#{role}@example.com"
  end

  def can?(permission)
    permissions = PERMISSIONS.fetch(role)
    permissions == :all || permissions.include?(permission)
  end
end
