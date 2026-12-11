# BroHub

One Rails engine, one mount point, one sidebar and one audit log for four tools you can turn on one by one: EnvBro, SafeBro, CacheBro and DeadBro.

| Feature | Key | URL | What it does |
| --- | --- | --- | --- |
| **SafeBro** · audit | `:safe` | `/<mount>/safe` | Records every production console session (who, why, every command, encrypted at rest), locks sensitive data until `unlock!`, checks commands before they run, and gives reviewers a UI to approve or flag sessions. |
| **EnvBro** · config | `:env` | `/<mount>/env` | Propose changes to Rails encrypted credentials without holding the key. A reviewer uploads the proposed file and sees which keys changed, values masked unless revealed. |
| **DeadBro** · performance | `:apm` | `/<mount>/apm` | Your DeadBro stats (endpoints, errors, SQL, findings, deploys, status) inside the dashboard. Needs the separate `dead_bro` gem. |
| **CacheBro** · cache | `:cache` | `/<mount>/cache` | Browse, inspect, delete and purge your Rails Redis cache, every action audited. |

The combined audit log of every feature is at `/<mount>/audit`. A feature that is off has no routes, no sidebar section, no console patches, and does nothing at boot.

BroHub is a shell, not a security boundary: hiding a section is navigation. Every page checks its own permission.

Rails 7.1+, Ruby 3.3+, IRB 1.13+. Never stores secret values, cache values or console command text in the audit log: key names, patterns, counts and reasons only.

> **Read [What this is not](#what-this-is-not).** SafeBro is a deterrent and an audit trail. It is not a sandbox.

## Install

```ruby
# Gemfile
gem "bro_hub"
```

```sh
bundle install
bin/rails g bro_hub:install [--features=env,safe] [--mount-path=/bro_hub] [--migrate]
```

The generator writes `config/initializers/bro_hub.rb`, mounts the engine (`mount BroHub::Engine => "/bro_hub"`), copies the migration and prints next steps. Without `--features` it asks for each feature in a terminal; otherwise it turns on env, safe and cache, plus apm when the `dead_bro` gem is installed. Without `--migrate` it asks whether to run `bin/rails db:migrate` (in a terminal) or leaves it to you. It never overwrites an existing initializer or mount, so running it again is safe, and is how an upgrade picks up new migrations.

Then say who may do what. **Everything is denied until you say so** (see [Configuration](#configuration)). If the tables are missing, every hub page renders a 503 telling you to run `bin/rails g bro_hub:install` and `bin/rails db:migrate`.

### Which version

Use **0.3.0 or newer**. Earlier releases are superseded and should be ignored; nothing from them is read or migrated.

### Turning a feature on later

Add it to `config.features` in the initializer and set its permissions:

```ruby
BroHub.configure do |config|
  config.features = %i[ env safe cache apm ]
end
```

The `:apm` feature needs `gem "dead_bro"` in your Gemfile; without it BroHub raises an error at boot that says so. Re-run `bin/rails g bro_hub:install` and `bin/rails db:migrate` after upgrading the gem.

## Configuration

Everything is in `config/initializers/bro_hub.rb`, as `BroHub.configure { |config| ... }`, readable afterwards as `BroHub.config.<key>`.

### Shared settings

| Setting | What it does |
| --- | --- |
| `features` | Which features are on, any of `:safe :env :apm :cache`. Default none. |
| `current_user` | `->(controller) { user }`. Default calls `current_user`, then `Current.user` (Rails 8 authentication generator). |
| `user_label` | `->(user) { text }` shown top right. Default tries `email`, `email_address`, `name`. |
| `parent_controller` | Controller the hub's pages inherit from, so your authentication runs. Default `"::ApplicationController"`. |
| `require_ssl` | Refuse plain HTTP. Default `Rails.env.production?`. |

Every hub response sends `Cache-Control: no-store`. Permissions are lambdas that receive the signed-in user (nil when signed out). A feature's section only shows for people holding one of its permissions.

### SafeBro (`BroHub.config.safe`)

Audited, guarded Rails console access, with a built-in review UI. Every session records who opened it and why. Every command is checked before it runs and stored encrypted. Sensitive data stays locked until the person explains why they need it, and reviewers approve or flag each session.

```ruby
config.safe.can_audit = ->(user) { user.admin? }   # who may review sessions
```

Nothing is installed by loading the gem. Protection starts when a console starts, in `config.safe.protected_environments` (default `production`).

**Telling SafeBro who is at the console.** It reads `CONSOLE_USER`. A name is only as trustworthy as whatever sets it. Prefer the server setting it:

```
# ~/.ssh/authorized_keys on the server, one line per person
environment="CONSOLE_USER=jane" ssh-ed25519 AAAA... jane@laptop
```

(needs `PermitUserEnvironment yes` in `sshd_config`). A client-side `SetEnv` works too, but then anyone can claim to be anyone. With no `CONSOLE_USER` the console refuses to start. Use `config.safe.username_resolver = -> { ... }`, or `config.safe.ask_for_username_if_empty = true` to ask on the terminal. With no terminal, set `CONSOLE_REASON` (for example `CONSOLE_REASON="deploy check" rails console`); `unlock!` always needs a terminal.

**Which SSH key they used.** When people share one login, the key is what tells them apart, whatever name they give. SafeBro stores the fingerprint of the key from `CONSOLE_SSH_KEY_FINGERPRINT` (for example `SHA256:KwYDpH...`) with each session. Set it in your console wrapper: turn on `ExposeAuthInfo yes` in `sshd_config`, then read the key from the file sshd names in `$SSH_USER_AUTH`:

```sh
CONSOLE_SSH_KEY_FINGERPRINT=$(awk '$1 == "publickey" { k = $2 " " $3 } END { print k }' "$SSH_USER_AUTH" | ssh-keygen -lf - | awk '{ print $2 }')
docker run -e CONSOLE_USER -e CONSOLE_SSH_KEY_FINGERPRINT -e CONSOLE_CLIENT_IP="${SSH_CLIENT%% *}" ...
```

The review UI shows the key next to the name, tags sessions whose key was also used under another name, and filters sessions by key. Like the name, the fingerprint is only as trustworthy as whatever sets it.

**What it looks like**

```
$ rails console
You have access to production data here. That's a big deal. ...
jane, why are you using this console today?
> Fixing invoice 12, ticket #4521

myapp(prod):002> ENV["STRIPE_SECRET_KEY"]
SafeBro: flagged for review - Access to env is protected. (STRIPE_SECRET_KEY) Run unlock! ...

myapp(prod):003> unlock! :env
> Ticket #4521: customer asked us to rotate their key
Unlocked. We pay extra close attention to everything you do now. Type lock! to protect it again.
```

| Command | What it does |
| --- | --- |
| `unlock!` | Unlock everything. Asks for a justification and records it. |
| `unlock! :credentials` | Unlock only some resources (`encrypted_data`, `credentials`, `env`, `files`, `network`). |
| `lock!` | Lock again. |

**What is protected** (`protected_resources`, all on by default)

| Resource | While locked |
| --- | --- |
| `encrypted_data` | Active Record encrypted attributes read as ciphertext and can't be written. |
| `credentials` | `Rails.application.credentials`, `secret_key_base`, `key_generator`, `message_verifier` and the encrypted file classes raise when called from the console. |
| `env` | `ENV["SOME_SECRET"]` raises for names matching `protected_env_patterns`. Dumping `ENV` (`to_h`, `each`, `each_value`, `except`, `filter_map`, `inspect`, ...) filters those values. |
| `files` | `master.key`, `credentials/*.key` and `.env*` files can't be read or copied. |
| `network` | Connections to `protected_urls` fail, including writes on connections opened earlier. |

Library code is not affected: Rails reading its credentials while it runs your command works. Only calls made directly from what the person typed are blocked, except `network` and `inspect`, which apply to anything running during a command.

**Guardrails.** Each command is checked before it runs. Blocked: reopening protected classes, referencing `BroHub`/`IRB`/`ObjectSpace`, and calling `eval`, `Binding#eval`, `instance_eval`, `class_eval`, `system`, `exec`, `spawn`, backticks, `IO.popen`, and others. `load` is blocked at runtime when called from the console. Flagged: commands mentioning `secret`, `credentials`, `ENV`, `master.key`, ... run but are marked suspicious. Runtime backstops cover `send(:eval, ...)` and `Object.const_get("Bro" + "Hub")`. `super_method` is forbidden, so a guard can't be walked past to the original method. A probe the command rescues itself (`ENV["X_SECRET"] rescue nil`) is still flagged. The audit trail is guarded from what's typed at the console: SQL mentioning BroHub's tables is refused, and `raw_connection` and `with_raw_connection` are locked (under `credentials`, so `unlock!` opens them). SafeBro's classes, its guard modules and its config are frozen once installed. See [What this is not](#what-this-is-not) for the limits.

| Setting | Default and purpose |
| --- | --- |
| `protected_environments` | `%w[production]`. Consoles in these environments are recorded and guarded. |
| `enabled` | Force on or off regardless of environment. |
| `audit_runner` | `false`. Also record `rails runner` as sessions (`CONSOLE_USER` and `CONSOLE_REASON` are used if set). Runners aren't shielded. |
| `username_resolver`, `ask_for_username_if_empty` | See above. |
| `ssh_key_fingerprint_resolver` | The SSH key the person logged in with. Default `CONSOLE_SSH_KEY_FINGERPRINT`; anything that isn't an OpenSSH fingerprint (`SHA256:...` or `MD5:...`) is ignored. |
| `client_ip_resolver` | Where the person connected from. Default `CONSOLE_CLIENT_IP`, then `SSH_CLIENT` / `SSH_CONNECTION`; anything that isn't an IP is ignored. Behind a container wrapper pass it in: `docker run -e CONSOLE_USER -e CONSOLE_CLIENT_IP="${SSH_CLIENT%% *}" ...`. |
| `protected_resources`, `protected_urls`, `protected_env_patterns`, `protected_file_patterns` | What is locked. |
| `forbidden_reopening`, `forbidden_constants`, `forbidden_methods`, `runtime_only_methods`, `suspicious_terms` | Guardrails, for example `config.safe.forbidden_methods += [ "Kernel#open" ]`, `config.safe.forbidden_constants[:locked] += [ "Net::HTTP" ]`, `config.safe.suspicious_terms += [ "DROP TABLE" ]`. |
| `freeze_internals` | `true`. Freeze the classes and config once installed. |
| `can_audit` | `->(user) { }` may review sessions. Denied by default. |
| `allow_self_audit` | `false`. May a reviewer approve their own sessions. |
| `console_username` | `->(user) { name }` the name a hub user goes by at the console (what `username_resolver` returns for them), so nobody reviews their own sessions. Default `BroHub.config.user_label`. **Set it:** `user_label` is usually an email and `CONSOLE_USER` a login name, so with the default they never match and self review isn't prevented. The Rules page warns until it's mapped, e.g. `config.safe.console_username = ->(user) { user.console_name }`. |
| `retention`, `keep_flagged` | `90.days`, `true`. Sessions older than this are removed (flagged ones kept). `nil` keeps everything. |
| `encryption_key` | 32 bytes (or a lambda) encrypting recorded commands. Default derived from `secret_key_base`. |
| `welcome_message`, `unlock_prompt`, `unlocked_message`, `locked_message` | Texts shown in the console. |

**Reviewing sessions** at `/<mount>/safe`: Sessions (filterable; open one to read it and approve it or flag it with notes), Flagged commands, Unlocks (who, which resources, the reason) and Rules (a read-only view of what's locked, blocked and flagged). Reviews are append-only: the latest decides the status and the history is kept. Command text and notes are encrypted at rest. When a session is purged, the hub audit trail rows for it are removed too.

**Retention.** Schedule `BroHub::Safe::PurgeJob` (daily) or run `bin/rails bro_hub:safe:purge`.

**Notifications.** SafeBro instruments `ActiveSupport::Notifications` with `<event>.bro_hub_safe`:

| Event | Payload |
| --- | --- |
| `session_started.bro_hub_safe` | `session:` |
| `unlocked.bro_hub_safe` | `session:`, `unlock:` |
| `command_flagged.bro_hub_safe` | `session:`, `command:`, `status:`, `reason:` |
| `session_flagged.bro_hub_safe` | `session:`, `reviewer:`, `notes:` |

```ruby
ActiveSupport::Notifications.subscribe(/\.bro_hub_safe\z/) do |name, _start, _finish, _id, payload|
  SecurityMailer.console_event(name, payload).deliver_later
end
```

**For gem authors.** Anything sensitive your gem exposes can use the same lock: add `config.safe.protected_resources += [ :billing ]` in the host app, and call `BroHub::Safe.guard!(:billing)` before revealing something. It does nothing outside a console command, and raises inside one until the person runs `unlock! :billing`.

#### What this is not

Ruby is too dynamic to sandbox. Someone determined who has a console on your production box can get around the static checks and the runtime guards, for example by reading process memory, speaking to the database driver directly, using `dbconsole`, or loading code from disk. SafeBro raises the cost, catches mistakes, makes honest people stop and explain, and leaves a record that dishonest attempts show up in. That's valuable, but it's not a boundary.

Specifically:

- Someone at the console can still reach SafeBro's own objects and change their state with `instance_variable_set`. That is flagged for review, not blocked.
- The audit trail is not tamper-proof. After `unlock! :credentials` the driver connection (`raw_connection`) runs SQL that SafeBro doesn't see. Keep a copy elsewhere (backups, database audit logs) if you need one nobody at the console can touch.
- Code run outside the console (a `require` of a file, ERB, another thread) isn't seen by the console-call guards.
- `reload!` and `debug=` don't work once internals are frozen. `config.safe.freeze_internals = false` turns freezing off.

If you need a boundary, build it outside Ruby:

- Don't leave the credentials key on machines people shell into. Deliver it to the app process only.
- Give console users a database role that can't read what they shouldn't.
- Control who can SSH in, and set `CONSOLE_USER` from the server side.
- Have a reviewer actually review sessions. An unreviewed audit trail deters nothing.

Not covered: `rails dbconsole`, a raw `psql`/`mysql` session, other process managers or shells, and Pry (SafeBro hooks IRB).

**Moving from console1984 and audits1984?** SafeBro is its own implementation, written from scratch, not a fork or copy of either. Don't run them side by side: both hook IRB and would record every command twice. Their `console1984_*` and `audits1984_*` tables are not read or migrated; keep them as long as you need the history. Map `protected_environments` to the same option and the auditor check to `config.safe.can_audit`.

### EnvBro (`BroHub.config.env`)

Propose changes to Rails encrypted credentials without holding the key. EnvBro manages the credentials of the environment it runs in (`production.yml.enc` on production). It never writes to the credentials file.

1. **Propose.** The user sees key names, never values. EnvBro decrypts the deployed file in memory, applies the changes, re-encrypts it with the same key and returns it as a download to commit on a branch.
2. **Metadata.** The new file includes a top-level key (`config.env.metadata_key`, default `env_bro`) with a proposal id, the SHA-256 of the file it was built on, the author, the time and the declared changes.
3. **Review.** The reviewer uploads the proposed file and sees added, changed and removed keys, values masked unless revealed. *Outdated base* appears when it was built on a different version than the one compared against; *not built with EnvBro* when it has no metadata.
4. **Audit.** Proposals, reviews and every reveal go to the audit log with key names only.
5. **Deployment tracking.** On boot EnvBro records when the running credentials came from a proposal, so the log shows each as *live since ...*, *deployed, replaced since*, *superseded* or *not deployed yet*. Every deployment is recorded, so rollbacks show the right live proposal. The check never stops the app from booting.

```ruby
config.env.can_review  = ->(user) { user.admin? }      # upload a proposal and see what changed
config.env.can_create  = ->(user) { user.developer? }  # propose new keys
config.env.can_update  = ->(user) { user.developer? }  # propose new values
config.env.can_destroy = ->(user) { user.developer? }  # propose removing keys
config.env.can_reveal  = ->(user) { user.admin? }      # see actual values in a review (audited)
```

Higher includes lower: review includes create, update and destroy; reveal includes everything. `config.env.can_propose = ->(user) { ... }` sets create, update and destroy at once. Other settings: `metadata_key` (`nil` disables metadata, the outdated-base warning and deployment tracking), `track_deployments` (default `true`), `max_upload_bytes` (default 1 MB; caps both the uploaded files and the files the reveal form sends back).

### CacheBro (`BroHub.config.cache`)

Browse, inspect and purge the Rails **Redis** cache: search keys (plain text matches anywhere, `*` and `?` make a pattern), see expiry and size, reveal a value (its own permission, always audited), delete one key, purge a pattern (you see the count and a sample first), flush a store's namespace (you type its name to confirm).

Give your cache store a namespace, so CacheBro stays out of keys that aren't the cache's:

```ruby
config.cache_store = :redis_cache_store, { url: ENV["REDIS_URL"], namespace: "myapp" }
```

Without one you get a warning and Flush is disabled.

```ruby
config.cache.can_view_keys   = ->(user) { user.developer? }  # open CacheBro, search keys, TTL and size
config.cache.can_view_values = ->(user) { user.senior? }     # reveal values (audited; may hold personal data)
config.cache.can_delete      = ->(user) { user.developer? }
config.cache.can_purge       = ->(user) { user.senior? }
config.cache.can_flush       = ->(user) { user.admin? }
config.cache.can_audit       = ->(user) { user.admin? }
```

Higher includes lower: flush includes purge and delete, purge includes delete, and all include view_keys. `can_view_values` and `can_audit` stand alone. Other settings: `stores` (`{ "Name" => -> { store } }`, only `:redis_cache_store` is supported), `reason_required_for` (any of `:reveal :delete :purge :flush`, default `%i[purge flush]`), `max_purge_keys` (100,000), `page_size`, `scan_count`, `scan_budget`, `value_preview_length`, `audit_sample_size`.

### DeadBro (`BroHub.config.apm`)

Reads DeadBro with the API key the `dead_bro` gem already uses, so there is nothing to configure except who may look. Pages: Overview, Endpoints, Errors, SQL queries, Findings, Deploys and Status. The pages show SQL, exception messages and request paths, so keep it to people who can already see that. It keeps no audit trail of its own.

```ruby
config.apm.can_view = ->(user) { user.admin? }
```

Other settings: `cache_ttl` (seconds a response is cached in `Rails.cache`, default 30, 0 = off), `api_key`, `base_url`, `open_timeout`, `read_timeout`. Needs `gem "dead_bro"` and `:apm` in `config.features`.

### Audit log

Every feature writes its key moments (a proposal, a reveal, a purge, a session starting, an unlock with its justification, a reviewer's verdict) to one table, shown at `/<mount>/audit`. People only see the rows of features whose audit they may read. Rows are append-only.

## Uninstall

```sh
bin/rails g bro_hub:uninstall [--force]
bin/rails db:migrate
```

This writes a migration that drops every BroHub table (the audit history and console sessions go with it), removes the initializer and the mount, then you remove `gem "bro_hub"` from the Gemfile. Without a terminal it needs `--force`.

## Development

```sh
bin/rails test
REDIS_URL=redis://localhost:6379/15 bin/rails test                                        # includes the Redis tests
BUNDLE_GEMFILE=gemfiles/rails_7_1.gemfile bin/rails test                                   # Rails 7.1
bin/rubocop
```

## License

MIT.

---

Built by the [DeadBro team](https://www.deadbro.com).
