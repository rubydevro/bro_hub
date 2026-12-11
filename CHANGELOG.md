# Changelog

## Unreleased

- SafeBro stores the fingerprint of the SSH key the person logged in with, read from `CONSOLE_SSH_KEY_FINGERPRINT` (`config.safe.ssh_key_fingerprint_resolver`). The review UI shows it next to the name, tags sessions whose key was also used under another name, and filters by key.
- New migration: run `bin/rails g bro_hub:install` (or `bin/rails bro_hub:install:migrations`) and `bin/rails db:migrate` after upgrading. Until it has run, hub pages show the "run db:migrate" page and consoles in protected environments refuse to start.
- Drop migrations from `bro_hub:uninstall` now rebuild the tables with `BroHub::Schema.create_tables!`, which runs every migration.

## 0.3.0

The first release to use. Earlier versions are superseded and should be ignored.

BroHub is one Rails engine with four opt-in features, switched on with `config.features`:

- `:safe` (SafeBro): audited, guarded production console with a review UI.
- `:env` (EnvBro): propose and review changes to encrypted credentials without holding the key.
- `:cache` (CacheBro): browse, inspect, delete, purge and flush the Rails Redis cache.
- `:apm` (DeadBro): DeadBro stats inside the dashboard. Needs the separate `dead_bro` gem.

Highlights:

- `bin/rails g bro_hub:install [--features=env,safe] [--mount-path=/bro_hub] [--migrate]` writes the initializer, mounts the engine, copies the one migration and prints next steps. Running it again is safe.
- `bin/rails g bro_hub:uninstall` generates a migration that drops every BroHub table, and removes the initializer and the mount.
- One migration creates every table. When a table or column is missing, every hub page renders a 503 telling you to run the installer and `db:migrate`.
- A feature that is off has no routes, no sidebar section, no console patches, and does nothing at boot.
- One combined audit log at `/<mount>/audit`, with key names, patterns, counts and reasons only, never secret values, cache values or command text.
- Requires Ruby 3.3+, Rails 7.1+ and IRB 1.13+.
