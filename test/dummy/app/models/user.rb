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
    "nobody" => []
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
