# Changelog

## 0.3.0

EnvBro, SafeBro, CacheBro and DeadBroHub are merged into this gem. They are now opt-in features of BroHub: `:env`, `:safe`, `:cache` and `:apm`, switched on with `config.features`. The `dead_bro` APM agent stays a separate gem and is only needed when `:apm` is on.

### New install and uninstall flow

- `bin/rails g bro_hub:install [--features=env,safe] [--mount-path=/bro_hub] [--migrate]` writes the initializer, mounts the engine, copies the one migration and prints next steps. Running it again is safe.
- `bin/rails g bro_hub:uninstall` generates a migration that drops every BroHub table, and removes the initializer and the mount.
- When a table or column is missing, every hub page renders a 503 page telling you to run the installer and `db:migrate`.
- A feature that is off has no routes, no sidebar section and no console patches.

### Fixes folded in

- Env: every deployment is recorded, so rollbacks show the right live proposal. Uploads and the files the reveal form sends back are both capped by `max_upload_bytes`.
- Safe: `ENV` `each_value`, `except`, `assoc`, `rassoc`, `invert`, `filter_map` and `pretty_print` are filtered; `delete` of a protected name, `shift`, `delete_if`, `keep_if`, `select!`, `filter!`, `reject!`, `replace`, and `update`/`merge!` with a block raise while locked. A probe the command rescues itself is still flagged. Every guard module is frozen with the rest. `Binding#eval` is forbidden. `load` is blocked at runtime. `raw_connection` and `with_raw_connection` are protected. The module and config are frozen. New `console_username` setting maps hub users to console names, so self-review is prevented. Purging a session removes its hub trail rows.
- Removed `X-Cascade` and `RootMiddleware`.

### Breaking changes (for users of the old gems)

- One migration creates every table: `bro_hub_audit_events` (same name as in 0.2.0, new columns and no unique `[parent_id, event]` index), `bro_hub_console_sessions`, `bro_hub_console_unlocks`, `bro_hub_console_commands`, `bro_hub_console_reviews`. The old gems' tables are not read or migrated.
- Safe notifications are now `<event>.bro_hub_safe` (`session_started`, `unlocked`, `command_flagged`, `session_flagged`). Update subscribers matching `.safe_bro`.
- Safe payload keys renamed: `unlocked` sends `unlock:` (was `access:`), `session_flagged` sends `reviewer:` (was `auditor:`).
- Route helpers are prefixed with the feature key (`safe_sessions_path`, `env_new_proposal_path`), and URLs are `/<mount>/safe`, `/env`, `/cache`, `/apm`.
- Configuration moved to `BroHub.config.<key>` (`config.safe`, `config.env`, `config.cache`, `config.apm`). Shared settings (`parent_controller`, `current_user`, `user_label`, `require_ssl`, `brand_name`, `brand_url`) live once on `BroHub.config`.
- `BroHub` is a forbidden constant in the console (it replaces `SafeBro`).

### Upgrading from bro_hub 0.2.0

There is no data migration: 0.3.0 starts clean.

1. Drop the old `bro_hub_audit_events` table (its rows are lost) and delete the copied `db/migrate/*_create_bro_hub_audit_events.bro_hub.rb` migration.
2. Run `bin/rails g bro_hub:install`, then `bin/rails db:migrate`.
3. Add `config.features = %i[ ... ]` to your existing initializer; the installer leaves it alone and warns when the line is missing. Until it's there no feature is on.

Users of `env_bro`, `safe_bro`, `cache_bro` or `dead_bro_hub`: remove those gems, their initializers and their tables. Nothing is migrated.
