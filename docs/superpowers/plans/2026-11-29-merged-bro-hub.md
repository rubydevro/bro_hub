# Merged BroHub Gem Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fold EnvBro, SafeBro, CacheBro and DeadBroHub into the `bro_hub` gem as opt-in features: one Gemfile line, one initializer, one migration, one mount.

**Architecture:** One Rails engine (`BroHub::Engine`, `isolate_namespace BroHub`). Each feature is a namespace inside it (`BroHub::Env`, `BroHub::Safe`, `BroHub::Cache`, `BroHub::Apm`) with its own controllers, views and a small config object hanging off `BroHub.config`. Its routes are drawn under `/<mount>/<feature>`, and its sidebar section is registered, only when the feature is listed in `config.features`. Every table is created by one migration whether a feature is on or not, so turning a feature on later is a config change only.

**Tech Stack:** Ruby >= 3.2, Rails >= 7.1, Minitest with a dummy app (sqlite3), IRB >= 1.13 (Safe), Redis (Cache tests), `dead_bro` gem (Apm, optional at runtime).

**Spec:** the "Design" section below. It records what was agreed in conversation on 2026-11-29; there is no separate spec file.

**Sources being merged (read these when porting):** `rubydevro/env_bro` 0.3.0, `rubydevro/safe_bro` 0.3.0, `rubydevro/cache_bro` 0.2.0, `rubydevro/dead_bro_hub` 0.1.2, and this repo (`bro_hub` 0.2.0). Clone them next to this repo; each port task names the files to move.

---

## Design

- **One gem, `bro_hub`.** The `dead_bro` APM agent stays a separate gem and is never a gemspec dependency. The Apm feature requires it at boot, only when it is enabled.
- **Brand.** The product is BroHub, "built by the DeadBro team". The top bar keeps the skull and "powered by DeadBro". Sidebar sections keep the product names: **EnvBro · config**, **SafeBro · audit**, **CacheBro · cache**, **DeadBro · performance**.
- **Features are opt-in:** `config.features = %i[env safe cache apm]` (any subset). A feature that is off has no routes, no sidebar section, no console patches, and does nothing at boot.
- **Shared settings live once on `BroHub.config`:** `parent_controller`, `current_user`, `user_label`, `require_ssl`, `brand_name`, `brand_url`. Feature configs keep only their own settings (permissions and tuning). Nothing is duplicated per feature.
- **One migration creates every table.** Clean names, no compatibility with the old gems' tables (nobody uses them).
- **Install:** `bin/rails g bro_hub:install [--features=env,safe] [--mount-path=/bro_hub]` writes the initializer, mounts the engine, copies migrations and prints next steps. Re-running it is safe and is how upgrades pick up new migrations.
- **Schema check:** when a table or column the gem expects is missing, every hub page renders a 503 "run `bin/rails g bro_hub:install`, then `bin/rails db:migrate`" page instead of erroring.
- **Uninstall:** `bin/rails g bro_hub:uninstall` generates a migration that drops every BroHub table, and removes the initializer and the mount.
- **Fixes from the 2026-11-29 review land in the ports:** Safe ENV guard gaps, Safe module freezing, Safe forbidden methods, `raw_connection`, self-review mapping, narrow `rescue_from`, retention of hub trail rows; Env live-proposal after rollback, Env reveal size limit; `X-Cascade` (RootMiddleware is deleted).
- **Third-party sections:** out of scope. `BroHub.register` stays internal.

## Global Constraints

- Gem version `0.3.0`. `required_ruby_version >= 3.2`. Dependencies are exactly `rails >= 7.1` and `irb >= 1.13`.
- Feature keys, namespaces, URL segments and section labels:

  | key | namespace (was) | URL | section label | accent | order |
  |---|---|---|---|---|---|
  | `:safe` | `BroHub::Safe` (`SafeBro`) | `/<mount>/safe` | `SafeBro · audit` | `:red` | 10 |
  | `:env` | `BroHub::Env` (`EnvBro`) | `/<mount>/env` | `EnvBro · config` | `:green` | 20 |
  | `:apm` | `BroHub::Apm` (`DeadBroHub`) | `/<mount>/apm` | `DeadBro · performance` | `:violet` | 30 |
  | `:cache` | `BroHub::Cache` (`CacheBro`) | `/<mount>/cache` | `CacheBro · cache` | `:blue` | 40 |

- Tables (all created by `db/migrate/20261129000000_create_bro_hub_tables.rb`): `bro_hub_audit_events`, `bro_hub_console_sessions`, `bro_hub_console_unlocks`, `bro_hub_console_commands`, `bro_hub_console_reviews`.
- Safe model renames: `SafeBro::Session` → `BroHub::Safe::Session`, `SensitiveAccess` → `Unlock` (FK `unlock_id`), `Command` → `Command`, `Audit` → `Review` (so it never collides with `BroHub::Audit`).
- `source` values in `bro_hub_audit_events` are the feature keys as strings: `"env"`, `"safe"`, `"cache"`.
- Views live under `app/views/bro_hub/<key>/...`. Route helpers are prefixed with the key (`safe_sessions_path`, `env_new_proposal_path`).
- The audit log never stores secret values, cache values or console command text. Key names, patterns, counts and reasons only (unchanged rule from the old gems).
- Every hub response sends `Cache-Control: no-store` and `Pragma: no-cache`.
- Copy: when a feature is enabled but its dependency is missing, the error message is exactly `BroHub's apm feature needs the dead_bro gem. Add gem "dead_bro" to your Gemfile, or remove :apm from config.features.`

## Review Focus

1. **Only some features enabled** (`features = [:env]`): `/bro_hub/safe` is a 404, no SafeBro section appears in the sidebar, the combined audit log offers no Safe filter, and a console starts with no SafeBro patches. Tests: Task 3 (routes and sidebar), Task 7 (console).
2. **`:apm` enabled without `dead_bro` in the bundle:** boot fails with the exact copy above, not a `NameError` or `LoadError`. Test: Task 1.
3. **Gem updated or installed but not migrated:** hub pages return the 503 schema page instead of a 500, and a console with `:safe` enabled refuses to start with the same instruction. Tests: Task 2 (page), Task 7 (console).
4. **Installer run a second time on a configured app:** the initializer is untouched, the engine is mounted once, and only new migrations are copied. Test: Task 11.
5. **Signed-out visitor, or a signed-in user with no permissions,** opening `/bro_hub` or any feature page: a 403 forbidden page, never a redirect loop and never a 500. Test: Task 3.

---

## File Structure

```
lib/bro_hub.rb                      requires core, then every feature's lib (inert until enabled)
lib/bro_hub/configuration.rb        shared settings + features + per-feature config readers
lib/bro_hub/features.rb             FEATURES table (key → namespace, label, accent, order, items), feature? helpers
lib/bro_hub/schema.rb               EXPECTED tables/columns, missing
lib/bro_hub/engine.rb               engine, feature boot checks, console/runner hooks, sidebar registration
lib/bro_hub/{audit,section,registry,layout,controller_base,testing,version}.rb   (kept; RootMiddleware deleted)
lib/bro_hub/env/*.rb                from env_bro/lib/env_bro/*
lib/bro_hub/safe/*.rb, safe/guards/*.rb   from safe_bro/lib/safe_bro/*
lib/bro_hub/cache/*.rb              from cache_bro/lib/cache_bro/*
lib/bro_hub/apm/*.rb                from dead_bro_hub/lib/dead_bro_hub/*
lib/tasks/bro_hub.rake              safe:purge (was safe_bro:purge)
lib/generators/bro_hub/install/     install generator + templates/bro_hub.rb
lib/generators/bro_hub/uninstall/   uninstall generator + templates/drop_bro_hub_tables.rb.tt
app/controllers/bro_hub/feature_controller.rb   base for every feature controller
app/controllers/bro_hub/{env,safe,cache,apm}/*.rb
app/models/bro_hub/{env,safe,cache}/*.rb
app/views/bro_hub/{env,safe,cache,apm}/**
app/jobs/bro_hub/safe/purge_job.rb
config/routes.rb                    audit routes + per-feature scopes
db/migrate/20261129000000_create_bro_hub_tables.rb
test/dummy/                         one dummy app, all four features on
test/{core,env,safe,cache,apm}/...  ported unit tests
test/integration/...                ported integration tests
```

Deleted: `lib/bro_hub/root_middleware.rb`, `lib/generators/bro_hub/installable.rb`, `db/migrate/20261116000000_create_bro_hub_audit_events.rb`, the `test/support/fake_bros/` apps, and the `engine:` and `MINIMUM_VERSIONS` / direct-mount logic.

---

### Task 1: Configuration and features

**Files:**
- Create: `lib/bro_hub/features.rb`, `test/core/features_test.rb`
- Modify: `lib/bro_hub/configuration.rb`, `lib/bro_hub.rb`, `lib/bro_hub/engine.rb`, `test/bro_hub/configuration_test.rb` → move to `test/core/configuration_test.rb`

**Interfaces:**
- Produces:
  - `BroHub::FEATURES` — frozen Hash `{ safe: {...}, env: {...}, apm: {...}, cache: {...} }`, each with `namespace:` (String), `label:`, `accent:`, `order:` from the Global Constraints table.
  - `BroHub.config.features` → `Array<Symbol>`. `features=` accepts symbols or strings, raises `ArgumentError, "Unknown BroHub feature :foo. Choose from :safe, :env, :apm, :cache."` for unknown keys. Default `[]`.
  - `BroHub.feature?(key) -> Boolean`.
  - `BroHub.config.env`, `.safe`, `.cache`, `.apm` → that feature's `Configuration` instance. Each reader is added by the task that defines its class (Tasks 5–9).
  - `BroHub::MissingDependency < StandardError`.
  - `BroHub::Testing.with_features(*keys) { }` — sets `config.features`, reloads routes, rebuilds the registry, restores both after the block.

- [ ] **Step 1: Write the failing tests**

```ruby
# test/core/features_test.rb
test "features default to none" do
  assert_equal [], BroHub::Configuration.new.features
end

test "features accept strings and symbols" do
  config = BroHub::Configuration.new
  config.features = [ "env", :safe ]
  assert_equal %i[env safe], config.features
end

test "unknown feature is rejected" do
  error = assert_raises(ArgumentError) { BroHub::Configuration.new.features = [ :foo ] }
  assert_equal "Unknown BroHub feature :foo. Choose from :safe, :env, :apm, :cache.", error.message
end

test "apm without dead_bro fails with an instruction" do
  BroHub::Engine.stub(:require_dead_bro, -> { raise LoadError }) do
    error = assert_raises(BroHub::MissingDependency) { BroHub::Engine.check_dependencies!([ :apm ]) }
    assert_equal %(BroHub's apm feature needs the dead_bro gem. Add gem "dead_bro" to your Gemfile, or remove :apm from config.features.), error.message
  end
end
```

- [ ] **Step 2: Run them and see them fail**

Run: `bin/rails test test/core/features_test.rb`
Expected: FAIL (`uninitialized constant BroHub::MissingDependency` / no `features` method).

- [ ] **Step 3: Implement**
  - `Configuration#features`, `#features=` and `BroHub.feature?` as above.
  - `BroHub::Engine.check_dependencies!(features)` and `BroHub::Engine.require_dead_bro` (a `require "dead_bro"`). Call `check_dependencies!(BroHub.config.features)` from `initializer "bro_hub.features", after: :load_config_initializers`.
  - `require_ssl` default stays `Rails.env.production?`.

- [ ] **Step 4: Run them and see them pass**

Run: `bin/rails test test/core`
Expected: PASS.

- [ ] **Step 5: Commit** — `git commit -m "Add config.features and the dead_bro dependency check"`

---

### Task 2: One migration and the schema check

**Files:**
- Create: `db/migrate/20261129000000_create_bro_hub_tables.rb`, `lib/bro_hub/schema.rb`, `app/views/bro_hub/shared/schema_missing.html.erb`, `test/core/schema_test.rb`
- Delete: `db/migrate/20261116000000_create_bro_hub_audit_events.rb`
- Modify: `lib/bro_hub/testing.rb` (`MIGRATION` points at the new file; `load_schema` drops and recreates all five tables), `app/controllers/bro_hub/application_controller.rb`

**Interfaces:**
- Produces:
  - Migration class `CreateBroHubTables`.
  - `BroHub::Schema::EXPECTED` — `{ "table" => %w[columns...] }` for all five tables.
  - `BroHub::Schema.missing -> Array<String>` (`"bro_hub_console_sessions"` for a missing table, `"bro_hub_console_sessions.client_ip"` for a missing column). Returns `[]` when complete; rescues `ActiveRecord::ActiveRecordError` and returns `["database unavailable"]`.
  - `BroHub::Schema.ready? -> Boolean` (`missing.empty?`). Replaces `BroHub::Audit.ready?`.
  - `before_action :bro_hub_require_schema` on `BroHub::ApplicationController`, first in the chain (before any authorization), renders the schema page with status 503.

Table definitions:
- `bro_hub_audit_events`: as today, **minus** the unique index on `[parent_id, event]`. Add a plain index on `parent_id` (Task 5 needs several deployments per proposal).
- `bro_hub_console_sessions`: safe_bro's `safe_bro_sessions` columns plus `client_ip :string`.
- `bro_hub_console_unlocks`: safe_bro's `safe_bro_sensitive_accesses`.
- `bro_hub_console_commands`: safe_bro's `safe_bro_commands` with `unlock_id` in place of `sensitive_access_id`.
- `bro_hub_console_reviews`: safe_bro's `safe_bro_audits` with `reviewer :string, null: false` in place of `auditor`.
- Every `session_id` / `unlock_id` reference gets `foreign_key: { to_table: ... }`.

- [ ] **Step 1: Write the failing tests**

```ruby
# test/core/schema_test.rb
test "the migration creates everything the gem expects" do
  BroHub::Testing.load_schema
  assert_equal [], BroHub::Schema.missing
end

test "a missing column is named" do
  BroHub::Testing.load_schema
  ActiveRecord::Base.connection.remove_column :bro_hub_console_sessions, :client_ip
  assert_equal [ "bro_hub_console_sessions.client_ip" ], BroHub::Schema.missing
ensure
  BroHub::Testing.load_schema
end

# test/integration/schema_page_test.rb
test "hub pages ask for the migration instead of failing" do
  ActiveRecord::Base.connection.drop_table :bro_hub_console_reviews
  get "/bro_hub/audit"
  assert_response :service_unavailable
  assert_includes response.body, "bin/rails g bro_hub:install"
  assert_includes response.body, "bin/rails db:migrate"
ensure
  BroHub::Testing.load_schema
end
```

- [ ] **Step 2: Run them and see them fail** — `bin/rails test test/core/schema_test.rb test/integration/schema_page_test.rb` → FAIL (no `BroHub::Schema`).
- [ ] **Step 3: Implement** the migration, `BroHub::Schema`, the 503 page and the before_action.
- [ ] **Step 4: Run them and see them pass** — same command → PASS.
- [ ] **Step 5: Commit** — `git commit -m "Create every BroHub table in one migration; show a migrate page when the schema is behind"`

---

### Task 3: One engine, feature routes and the sidebar

**Files:**
- Modify: `config/routes.rb`, `lib/bro_hub/engine.rb`, `lib/bro_hub/section.rb` (drop `engine:`), `lib/bro_hub/registry.rb`, `app/helpers/bro_hub/application_helper.rb` (base path is `request.script_name` + `/<key>`; drop `bro_hub.root`), `app/controllers/bro_hub/home_controller.rb`
- Create: `app/controllers/bro_hub/feature_controller.rb`, `test/integration/features_routing_test.rb`
- Delete: `lib/bro_hub/root_middleware.rb`, `test/support/fake_bros/**`, direct-mount code in the install generator
- Port: `test/integration/shell_test.rb` to use real features instead of fake bros

**Interfaces:**
- Consumes: `BroHub.config.features`, `BroHub::FEATURES` (Task 1).
- Produces:
  - Routes: `scope "<key>", module: "<key>", as: "<key>" do ... end` per enabled feature, drawn from `config/routes.rb` by `load` of `config/routes/<key>.rb` (one routes file per feature, added by Tasks 5–9).
  - `BroHub::FeatureController < BroHub::ApplicationController` with class method `bro_hub_feature(key)`. It sets the sidebar section and raises `BroHub::Forbidden` unless `BroHub.config.public_send(key).allows_any?(bro_hub_user)`; `BroHub::Forbidden` renders `bro_hub/shared/forbidden` with 403.
  - Each feature config (Tasks 5–9) implements `allows_any?(user) -> Boolean` (may see the section at all) and `audit_visible?(user) -> Boolean`.
  - Sidebar sections are registered in `initializer "bro_hub.sections", after: "bro_hub.features"` from `FEATURES` for enabled features only; items come from each feature's `BroHub::<Ns>::SIDEBAR_ITEMS` constant.

- [ ] **Step 1: Write the failing tests**

```ruby
# test/integration/features_routing_test.rb
test "a disabled feature has no routes and no section" do
  BroHub::Testing.with_features(:env) do
    sign_in admin
    get "/bro_hub/safe"
    assert_response :not_found
    get "/bro_hub/env"
    assert_response :success
    assert_no_match "SafeBro · audit", response.body
  end
end

test "the hub root sends people to their first section" do
  sign_in admin
  get "/bro_hub"
  assert_redirected_to "/bro_hub/safe"
end

test "signed out gets 403 everywhere" do
  [ "/bro_hub", "/bro_hub/env", "/bro_hub/safe", "/bro_hub/cache", "/bro_hub/apm", "/bro_hub/audit" ].each do |path|
    get path
    assert_response :forbidden, path
  end
end

test "a user with no permissions gets 403, not a redirect" do
  sign_in nobody
  get "/bro_hub"
  assert_response :forbidden
end
```

(`sign_in`, `admin`, `nobody` are dummy-app test helpers: the dummy `ApplicationController#current_user` reads a cookie set by `sign_in`; `admin` passes every permission, `nobody` passes none.)

- [ ] **Step 2: Run them and see them fail** — `bin/rails test test/integration/features_routing_test.rb` → FAIL.
- [ ] **Step 3: Implement** the routes, `FeatureController`, section registration and helper changes. Until Tasks 5–9 land, each feature routes file draws only `root` to a placeholder controller so these tests can pass; each port task replaces its placeholder.
- [ ] **Step 4: Run all tests** — `bin/rails test` → PASS.
- [ ] **Step 5: Commit** — `git commit -m "One engine: feature routes and sidebar sections from config.features"`

---

### Task 4: Combined audit log on features

**Files:**
- Modify: `app/controllers/bro_hub/audit_events_controller.rb`, `app/views/bro_hub/audit_events/*.html.erb`, `app/models/bro_hub/audit_event.rb`, `lib/bro_hub/registry.rb`
- Port: `test/integration/audit_log_test.rb`

**Interfaces:**
- Consumes: `audit_visible?(user)` per feature config (Task 3).
- Produces: `BroHub::AuditEvent.for_feature(key)` scope (`where(source: key.to_s)`), used by Env, Safe and Cache instead of the old `default_scope` subclasses.

- [ ] **Step 1: Write the failing test**

```ruby
test "rows of disabled features are not listed" do
  BroHub::Audit.record(source: :cache, event: :keys_purged, user: "jane")
  BroHub::Audit.record(source: :env, event: :proposal_created, user: "jane")
  BroHub::Testing.with_features(:env) do
    sign_in admin
    get "/bro_hub/audit"
    assert_select "tr.bh-event", 1
    assert_select "select[name=source] option", text: "CacheBro", count: 0
  end
end
```

- [ ] **Step 2: Run it and see it fail.**
- [ ] **Step 3: Implement**: `visible` scopes to sources of enabled features whose `audit_visible?(user)` is true.
- [ ] **Step 4: Run** `bin/rails test test/integration/audit_log_test.rb` → PASS.
- [ ] **Step 5: Commit** — `git commit -m "Combined audit log follows enabled features"`

---

### Task 5: Port EnvBro to `BroHub::Env`, with the rollback fix

**Files:**
- Move: `env_bro/lib/env_bro/{credentials,differ,editor,encrypted_blob,environment,deployments,audit}.rb` → `lib/bro_hub/env/`; `configuration.rb` → `lib/bro_hub/env/configuration.rb` (drop `parent_controller`, `current_user`, `user_label`, `require_ssl`)
- Move: controllers → `app/controllers/bro_hub/env/`, views → `app/views/bro_hub/env/`, model → `app/models/bro_hub/env/audit_event.rb`
- Create: `config/routes/env.rb`
- Move tests: `env_bro/test/env_bro/*` → `test/env/`, `env_bro/test/integration/*` → `test/integration/env/`

**Interfaces:**
- Consumes: `BroHub::FeatureController.bro_hub_feature(:env)`, `BroHub::AuditEvent.for_feature`, `BroHub.config.user_label`.
- Produces: `BroHub.config.env` (`BroHub::Env::Configuration`) with `can_create/update/destroy/review/reveal`, `can_propose=`, `allows?(user, permission)`, `allows_any?(user)` (= propose or review), `audit_visible?(user)` (= review), `metadata_key`, `max_upload_bytes`, `track_deployments`. `BroHub::Env::SIDEBAR_ITEMS` as in env_bro's `BRO_HUB_ITEMS`. Deployment tracking runs in `config.after_initialize` only when `BroHub.feature?(:env)`.

Behavior change (rollback fix): on boot, `Deployments.track` compares the running file's digest with the **latest** deployment row's digest. If they differ, it writes a new row: `proposal_deployed` with `parent` = the matching proposal, or `credentials_deployed` with no parent when no proposal matches. `live_proposal` is the latest deployment row's proposal (nil when the latest row is `credentials_deployed`). `EVENTS` gains `credentials_deployed`.

- [ ] **Step 1: Port the files and tests, renaming `EnvBro` → `BroHub::Env` and route helpers to the `env_` prefix.** Remove `test/env_bro/configuration_test.rb` assertions about the dropped shared settings.
- [ ] **Step 2: Run the ported tests** — `bin/rails test test/env test/integration/env` → PASS (except tests that assert the old one-deployment-per-proposal rule; update those in Step 3).
- [ ] **Step 3: Write the failing tests**

```ruby
# test/env/deployments_test.rb
test "rolling back to an earlier proposal makes it live again" do
  first = deploy_proposal("a" => "1")
  second = deploy_proposal("a" => "2")
  assert_equal second, BroHub::Env::AuditEvent.live_proposal
  boot_with(first.file)              # helper: writes the file, calls Deployments.track
  assert_equal first, BroHub::Env::AuditEvent.live_proposal
  assert_equal 3, BroHub::Env::AuditEvent.deployments.count
end

test "a file not made by EnvBro is recorded and nothing is live" do
  deploy_proposal("a" => "1")
  boot_with(encrypt("a" => "hand edited"))
  assert_nil BroHub::Env::AuditEvent.live_proposal
  assert_equal "credentials_deployed", BroHub::Env::AuditEvent.recent.first.event
end

test "booting twice with the same file records one row" do
  proposal = deploy_proposal("a" => "1")
  boot_with(proposal.file)
  assert_equal 1, BroHub::Env::AuditEvent.deployments.count
end

# test/integration/env/review_flow_test.rb
test "a reveal with an oversized file is refused" do
  post "/bro_hub/env/review/reveal", params: { proposed_enc: "x" * (BroHub.config.env.max_upload_bytes + 1), reveal_key: "*" }
  assert_response :unprocessable_entity
  assert_equal 0, BroHub::Env::AuditEvent.where(event: "values_revealed").count
end
```

- [ ] **Step 4: Run them and see them fail**, then implement the tracking change, `deployments` scope (both deployment events), the reveal size check, and `readonly?` → `persisted? || super`.
- [ ] **Step 5: Run** `bin/rails test test/env test/integration/env` → PASS.
- [ ] **Step 6: Commit** — `git commit -m "Port EnvBro into BroHub::Env; track every deployment so rollbacks show the right live proposal"`

---

### Task 6: Port CacheBro to `BroHub::Cache`

**Files:**
- Move: `cache_bro/lib/cache_bro/{redis_store,audit,errors}.rb` → `lib/bro_hub/cache/`, `configuration.rb` minus shared settings
- Move: controllers, views, model (`audit_event.rb` → `for_feature(:cache)`), `config/routes.rb` → `config/routes/cache.rb`
- Move tests → `test/cache/`, `test/integration/cache/`. Cache tests skip with a message when `REDIS_URL` is unset.
- Modify: `.github/workflows/ci.yml` adds the `redis:7` service and `REDIS_URL: redis://localhost:6379/15` (copy from cache_bro's CI).

**Interfaces:**
- Produces: `BroHub.config.cache` with cache_bro's permissions, `allows?`, `allows_any?` (= view_keys or audit), `audit_visible?` (= audit), `stores`, `scan_count`, `scan_budget`, `page_size`, `max_purge_keys`, `value_preview_length`, `audit_sample_size`, `reason_required_for`. `BroHub::Cache.store(name)`. `BroHub::Cache::SIDEBAR_ITEMS` from cache_bro's engine.

- [ ] **Step 1: Port files and tests** (`CacheBro` → `BroHub::Cache`, helpers → `cache_` prefix, `filter_parameters += %i[reason]` moves to the engine initializer, guarded by `feature?(:cache)`).
- [ ] **Step 2: Run** `REDIS_URL=redis://localhost:6379/15 bin/rails test test/cache test/integration/cache` → PASS.
- [ ] **Step 3: Commit** — `git commit -m "Port CacheBro into BroHub::Cache"`

---

### Task 7: Port SafeBro to `BroHub::Safe`

**Files:**
- Move: `safe_bro/lib/safe_bro/**` → `lib/bro_hub/safe/**`; models → `app/models/bro_hub/safe/` with the renames from Global Constraints and `self.table_name = "bro_hub_console_*"`; controllers, views, `purge_job.rb`; `config/routes.rb` → `config/routes/safe.rb`; `lib/tasks/safe_bro.rake` → `lib/tasks/bro_hub.rake` as `bro_hub:safe:purge`
- Move tests → `test/safe/`, `test/integration/safe/`, `test/e2e/safe/`
- Modify: `lib/bro_hub/engine.rb` (console and runner hooks)

**Interfaces:**
- Produces: `BroHub.config.safe` with safe_bro's settings minus shared ones, plus `allows_any?` and `audit_visible?` (both = `can_audit`). `BroHub::Safe.guard!(resource, detail = nil, locations: nil)` (public API for other code). `BroHub::Safe::Trail` writes `source: "safe"`. `SqlGuard::TABLES = /bro_hub_/i`. Notifications are instrumented as `"<event>.bro_hub_safe"`. Review route: `resources :sessions, only: %i[index show] { resources :reviews, only: :create }`, association `Session#reviews`.
- Engine hooks:
  ```ruby
  console { BroHub::Safe.supervisor.run_console if BroHub.feature?(:safe) && BroHub.config.safe.enabled? }
  runner  { BroHub::Safe.supervisor.run_runner if BroHub.feature?(:safe) && BroHub.config.safe.enabled? && BroHub.config.safe.audit_runner }
  ```
- Console start with an incomplete schema raises `BroHub::Safe::SchemaMissing` whose message is `BroHub's tables are missing or out of date. Run bin/rails g bro_hub:install, then bin/rails db:migrate.`

- [ ] **Step 1: Port files and tests** with the renames. `Review` uses `reviewer` (was `auditor`); views and controllers follow.
- [ ] **Step 2: Run** `bin/rails test test/safe test/integration/safe test/e2e/safe` → PASS.
- [ ] **Step 3: Write the failing tests**

```ruby
# test/safe/supervisor_test.rb
test "console refuses to start when the schema is behind" do
  ActiveRecord::Base.connection.drop_table :bro_hub_console_unlocks
  error = assert_raises(BroHub::Safe::SchemaMissing) { BroHub::Safe::Supervisor.new.start(username: "jane", reason: "x") }
  assert_includes error.message, "bin/rails g bro_hub:install"
ensure
  BroHub::Testing.load_schema
end

# test/e2e/safe/console_test.rb
test "with safe disabled, a console installs no guards" do
  BroHub::Testing.with_features(:env) do
    output = run_console("puts ENV.singleton_class.ancestors.map(&:name).grep(/BroHub/).inspect")
    assert_includes output, "[]"
  end
end
```

- [ ] **Step 4: Run them and see them fail**, implement the schema check at the top of `Supervisor#start`, then **run** → PASS.
- [ ] **Step 5: Commit** — `git commit -m "Port SafeBro into BroHub::Safe"`

---

### Task 8: Harden the Safe console (review findings)

**Files:**
- Modify: `lib/bro_hub/safe/guards/env_guard.rb`, `lib/bro_hub/safe.rb` (`lock_down!`), `lib/bro_hub/safe/configuration.rb`, `lib/bro_hub/safe/guards/sql_guard.rb`, `app/controllers/bro_hub/safe/*.rb`, `app/models/bro_hub/safe/session.rb`
- Test: `test/safe/guards/env_guard_test.rb`, `test/safe/lock_down_test.rb`, `test/safe/validator_test.rb`, `test/integration/safe/review_ui_test.rb`, `test/models/safe/session_test.rb`

**Interfaces:**
- Produces:
  - `EnvGuard::DUMPS` adds `each_value assoc rassoc invert except filter_map`; `EnvGuard::KEYED` unchanged.
  - `BroHub::Safe.lock_down!` instantiates `supervisor`, `shield`, `executor`, `recorder`, `validator` and then freezes the `BroHub::Safe` module.
  - Default `forbidden_methods` adds `Binding#eval Kernel#load Kernel.load`.
  - Default `suspicious_terms` adds `raw_connection`; `forbidden_constants[:locked]` unchanged. A `raw_connection` guard: `Guarded.install(ActiveRecord::ConnectionAdapters::AbstractAdapter, %i[raw_connection], :credentials)` so typing it while locked raises `ProtectedResource`.
  - `config.safe.console_username = ->(user) { BroHub.config.user_label.call(user) }` (default). The self-review check compares `console_username.call(user)` with `session.username`.
  - `ApplicationController` rescues only `BroHub::Forbidden`; other `BroHub::Safe::Error`s are no longer turned into 403s.
  - `Session.purge!` also deletes `BroHub::AuditEvent.for_feature(:safe).where(reference: purged_ids.map(&:to_s))`.

- [ ] **Step 1: Write the failing tests.** First add `typed(code)` to `test/test_helper.rb`: it runs `code` through `BroHub::Safe.executor.execute([code], console_path: "(irb)") { TOPLEVEL_BINDING.eval(code, "(irb)") }` inside a started session, so the guards see it as typed at the console.

```ruby
# env_guard_test.rb — while locked
%w[ ENV.each_value.to_a ENV.except("PATH").values ENV.assoc("MY_SECRET") ENV.rassoc("hunter2") ENV.invert.keys ].each do |code|
  test "#{code} does not leak a protected value" do
    ENV["MY_SECRET"] = "hunter2"
    refute_includes typed(code).to_s, "hunter2"
  end
end

# lock_down_test.rb
test "the module can't have its collaborators swapped" do
  BroHub::Safe.lock_down!
  assert BroHub::Safe.frozen?
  assert_raises(FrozenError) { BroHub::Safe.instance_variable_set(:@shield, Object.new) }
end

# validator_test.rb
test "binding.eval via public_send is blocked at runtime" do
  assert_raises(BroHub::Safe::ForbiddenCommand) { typed(%(binding.public_send("ev" + "al", "1"))) }
end
test "load is blocked" do
  assert_raises(BroHub::Safe::ForbiddenCommand) { typed(%(load "/tmp/x.rb")) }
end
test "raw_connection is protected while locked" do
  assert_raises(BroHub::Safe::ProtectedResource) { typed("ActiveRecord::Base.connection.raw_connection") }
end

# review_ui_test.rb
test "an auditor can't approve a session they ran under their console name" do
  BroHub.config.safe.console_username = ->(user) { user.email.split("@").first }
  session = create_session(username: "admin")      # admin's email is admin@example.com
  sign_in admin
  post "/bro_hub/safe/sessions/#{session.id}/reviews", params: { review: { status: "approved" } }
  assert_equal 0, session.reviews.count
end

# session_test.rb
test "purging a session removes its hub trail rows" do
  session = create_session(started_at: 100.days.ago)
  BroHub::Safe::Trail.record(:session_started, session: session)
  BroHub::Safe::Session.purge!(older_than: 90.days)
  assert_equal 0, BroHub::AuditEvent.for_feature(:safe).where(reference: session.id.to_s).count
end
```

- [ ] **Step 2: Run them and see them fail** — `bin/rails test test/safe test/integration/safe test/models/safe`.
- [ ] **Step 3: Implement** the changes listed under Interfaces.
- [ ] **Step 4: Run** the same command plus `test/e2e/safe` → PASS.
- [ ] **Step 5: Commit** — `git commit -m "Safe: close ENV, eval, load and raw_connection gaps; freeze the module; map console names for self-review"`

---

### Task 9: Port DeadBroHub to `BroHub::Apm`

**Files:**
- Move: `dead_bro_hub/lib/dead_bro_hub/{api,local_status}.rb` → `lib/bro_hub/apm/`, `configuration.rb` minus `parent_controller`/`current_user`; controllers, views, `config/routes.rb` → `config/routes/apm.rb`; tests → `test/apm/`, `test/integration/apm/`
- Modify: `Gemfile` (development group: `gem "dead_bro"`), `lib/bro_hub.rb` (`lib/bro_hub/apm/*` is required only by `check_dependencies!` after `require "dead_bro"` succeeds)

**Interfaces:**
- Produces: `BroHub.config.apm` with `can_view`, `api_key`, `base_url`, `cache_ttl`, `open_timeout`, `read_timeout`, `allows?(user)`, `allows_any?` (= `allows?`), `audit_visible?` (always false). Inside `BroHub::Apm`, always write `::DeadBro` for the agent gem.

- [ ] **Step 1: Port files and tests** (`DeadBroHub` → `BroHub::Apm`, helpers → `apm_` prefix).
- [ ] **Step 2: Run** `bin/rails test test/apm test/integration/apm` → PASS.
- [ ] **Step 3: Commit** — `git commit -m "Port DeadBroHub into BroHub::Apm; dead_bro stays optional"`

---

### Task 10: The initializer template

**Files:**
- Modify: `lib/generators/bro_hub/install/templates/bro_hub.rb`
- Test: `test/generators/install_generator_test.rb`

**Interfaces:**
- Produces: a template rendered with the chosen features. Each feature's block is present for all four features; disabled ones are commented out, so turning a feature on later means uncommenting one line and its block. Shape:

```ruby
BroHub.configure do |config|
  config.features = %i[ env safe cache ]   # add :apm to see DeadBro stats (needs gem "dead_bro")

  # Who is signed in. The default calls current_user, then Current.user.
  # config.current_user = ->(controller) { controller.current_user }

  # EnvBro: propose and review credentials changes
  config.env.can_review = ->(user) { user.try(:admin?) }
  ...
end
```

Every permission defaults to nobody in the gem; the template sets `->(user) { user.try(:admin?) }` for each feature's top permission and leaves the rest commented.

- [ ] **Step 1: Write the failing test** — `run_generator %w[--features=env,safe --mount-path=/admin/bro]`; assert the file has `config.features = %i[ env safe ]` and `# config.cache.can_view_keys`, and loading it in the dummy app produces `BroHub.config.features == %i[env safe]`.
- [ ] **Step 2: Run it and see it fail.**
- [ ] **Step 3: Implement** the ERB template.
- [ ] **Step 4: Run** `bin/rails test test/generators` → PASS.
- [ ] **Step 5: Commit** — `git commit -m "Initializer template covers every feature"`

---

### Task 11: The install generator

**Files:**
- Modify: `lib/generators/bro_hub/install/install_generator.rb`
- Delete: `lib/generators/bro_hub/installable.rb`, the `install_gems` / `remove_direct_mounts` / `MINIMUM_VERSIONS` code
- Test: `test/generators/install_generator_test.rb`

**Interfaces:**
- Options: `--features=env,safe,cache,apm` (when omitted and `$stdin.tty?`, ask one yes/no per feature; `:apm` defaults to yes only when `Gem.loaded_specs["dead_bro"]`; without a TTY the default is `env safe cache`, plus `apm` when `dead_bro` is loaded), `--mount-path` (unchanged behavior), `--migrate` / `--no-migrate` (when omitted and a TTY, ask "Run bin/rails db:migrate now? (Y/n)").
- Steps in order: write initializer (skip if present), mount (skip if `BroHub::Engine` already mounted), `rails_command "bro_hub:install:migrations"`, optional `rails_command "db:migrate"`, print next steps naming each enabled feature's URL.

- [ ] **Step 1: Write the failing tests**

```ruby
test "fresh install" do
  run_generator %w[--features=env,safe --mount-path=/bro_hub --no-migrate]
  assert_file "config/initializers/bro_hub.rb", /config.features = %i\[ env safe \]/
  assert_file "config/routes.rb", %r{mount BroHub::Engine => "/bro_hub"}
  assert_includes BroHub::Testing::RAILS_COMMANDS, "bro_hub:install:migrations"
  refute_includes BroHub::Testing::RAILS_COMMANDS, "db:migrate"
end

test "running it again changes nothing but migrations" do
  run_generator %w[--features=env --no-migrate]
  File.write(File.join(destination_root, "config/initializers/bro_hub.rb"), "# mine")
  BroHub::Testing::RAILS_COMMANDS.clear
  run_generator %w[--features=env,safe --no-migrate]
  assert_file "config/initializers/bro_hub.rb", "# mine"
  assert_equal 1, File.read(File.join(destination_root, "config/routes.rb")).scan("mount BroHub::Engine").size
  assert_equal [ "bro_hub:install:migrations" ], BroHub::Testing::RAILS_COMMANDS
end
```

(Copying only new migrations is Rails' own `install:migrations` behavior; the test proves the generator always calls it.)

- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `bin/rails test test/generators` → PASS.
- [ ] **Step 5: Commit** — `git commit -m "bro_hub:install picks features and can run the migration"`

---

### Task 12: The uninstall generator

**Files:**
- Create: `lib/generators/bro_hub/uninstall/uninstall_generator.rb`, `lib/generators/bro_hub/uninstall/templates/drop_bro_hub_tables.rb.tt`, `test/generators/uninstall_generator_test.rb`

**Interfaces:**
- Writes `db/migrate/<timestamp>_drop_bro_hub_tables.rb`: `up` drops the five tables (children first: commands, reviews, unlocks, sessions, audit_events); `down` re-runs `CreateBroHubTables#up` from the gem so a rollback recreates them empty. Removes `config/initializers/bro_hub.rb` and the `mount BroHub::Engine` line.
- Before writing anything, prints `This deletes BroHub's audit history and console sessions when the migration runs.` and, on a TTY, asks `Continue? (y/N)`; `--force` skips the question.

- [ ] **Step 1: Write the failing test** — after `run_generator %w[--force]` on an installed app: migration file exists and contains `drop_table :bro_hub_console_commands`; initializer is gone; routes no longer mention `BroHub::Engine`. Then run the generated migration's `up` against the test DB and assert `BroHub::Schema.missing.size == 5`, then `down` and assert `BroHub::Schema.missing == []`.
- [ ] **Step 2: Run it and see it fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `bin/rails test test/generators` → PASS.
- [ ] **Step 5: Commit** — `git commit -m "Add bro_hub:uninstall"`

---

### Task 13: Gemspec, README, CI and release notes

**Files:**
- Modify: `bro_hub.gemspec` (version 0.3.0, `irb >= 1.13`, summary/description name all four features and "Built by the DeadBro team"), `lib/bro_hub/version.rb`, `README.md`, `.github/workflows/ci.yml`
- Create: `CHANGELOG.md`

README outline: one-line pitch; feature table (EnvBro, SafeBro, CacheBro, DeadBro: what each does, its key, its URL); Install (two commands); Turning a feature on later; Configuration (shared settings, then one subsection per feature, moved from each old README); SafeBro's "What this is not" section unchanged; Uninstall; "Built by the DeadBro team" footer linking deadbro.com.

- [ ] **Step 1: Write the docs and bump the version.**
- [ ] **Step 2: Verify** — `gem build bro_hub.gemspec` succeeds and `tar -tf` on the built gem's `data.tar.gz` lists `db/migrate/20261129000000_create_bro_hub_tables.rb` and `lib/bro_hub/safe/shield.rb`; `bin/rubocop` → no offenses; `bin/rails test` and `BUNDLE_GEMFILE=gemfiles/rails_7_1.gemfile bin/rails test` → PASS.
- [ ] **Step 3: Commit** — `git commit -m "BroHub 0.3.0: EnvBro, SafeBro, CacheBro and DeadBro in one gem"`

After release (not part of this branch): archive `env_bro`, `safe_bro`, `cache_bro` and `dead_bro_hub` on GitHub with a README pointing to BroHub, and yank nothing.
