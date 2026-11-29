# Every table BroHub (and its opt-in features) uses. Unused features leave their tables empty.
class CreateBroHubTables < ActiveRecord::Migration[7.1]
  def change
    # One audit trail for every feature. Each feature writes its own rows (the `source` column) through BroHub::Audit.
    create_table :bro_hub_audit_events do |t|
      # The feature that wrote the row ("env", "safe", "cache") and what happened.
      t.string :source, null: false
      t.string :event, null: false
      t.string :user_label
      t.string :environment, null: false
      # Where it happened, when that is a thing: a cache store name, a console host.
      t.string :context
      # What it happened to: a key, a key pattern, a session.
      t.text :target
      t.integer :count
      t.text :reason
      t.string :ip
      # Lookups for features that link rows together: env keeps a proposal's token and the digest of its file here.
      t.string :reference
      t.string :digest
      t.references :parent, foreign_key: { to_table: :bro_hub_audit_events }, index: true
      # No column default: MySQL rejects defaults on JSON columns. BroHub::Audit.record always sets it.
      t.json :details, null: false
      t.datetime :created_at, null: false
    end

    add_index :bro_hub_audit_events, :created_at
    add_index :bro_hub_audit_events, [ :source, :created_at ]
    add_index :bro_hub_audit_events, [ :source, :event, :created_at ]
    add_index :bro_hub_audit_events, [ :user_label, :created_at ]
    add_index :bro_hub_audit_events, :reference
    add_index :bro_hub_audit_events, :digest

    # The safe feature: audited console sessions.
    create_table :bro_hub_console_sessions do |t|
      t.string :username, null: false
      t.text :reason, null: false
      t.string :source, null: false, default: "console"
      t.string :hostname
      t.integer :pid
      t.string :client_ip
      t.integer :review_status, null: false, default: 0
      t.datetime :started_at, null: false
      t.datetime :ended_at

      t.timestamps

      t.index :started_at
      t.index [ :username, :started_at ]
      t.index [ :review_status, :started_at ]
    end

    create_table :bro_hub_console_unlocks do |t|
      t.references :session, null: false, index: true, foreign_key: { to_table: :bro_hub_console_sessions }
      t.string :resources, null: false, default: "all"
      t.text :justification, null: false
      t.datetime :started_at, null: false
      t.datetime :ended_at

      t.timestamps
    end

    create_table :bro_hub_console_commands do |t|
      t.references :session, null: false, index: false, foreign_key: { to_table: :bro_hub_console_sessions }
      t.references :unlock, index: true, foreign_key: { to_table: :bro_hub_console_unlocks }
      t.text :statements
      t.integer :status, null: false, default: 0
      t.text :flag_reason

      t.timestamps

      t.index [ :session_id, :created_at ]
      t.index :status
    end

    create_table :bro_hub_console_reviews do |t|
      t.references :session, null: false, index: true, foreign_key: { to_table: :bro_hub_console_sessions }
      t.string :reviewer, null: false
      t.integer :status, null: false
      t.text :notes

      t.timestamps
    end
  end
end
