# The fingerprint of the SSH key the person logged in with (e.g. "SHA256:..."), stored next to the name they gave,
# so a reviewer can see which key was really used.
class AddSshKeyFingerprintToBroHubConsoleSessions < ActiveRecord::Migration[7.1]
  def change
    add_column :bro_hub_console_sessions, :ssh_key_fingerprint, :string
    add_index :bro_hub_console_sessions, [ :ssh_key_fingerprint, :started_at ]
  end
end
