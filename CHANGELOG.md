# Changelog

## [Unreleased]

### Fixed
- `UPDATE ... SET tenant_id = ...` no longer counts as a tenant filter; only the `WHERE` clause does.
- String literals containing `--` or `/*` no longer cause false positives.
- `FOR UPDATE`, `FOR NO KEY UPDATE` and `ON CONFLICT ... DO UPDATE` are no longer read as table names.
- Every table in a comma-separated `FROM a, b` list is now checked, not only the first.
- The `SELECT` part of `INSERT ... SELECT` is now checked for a tenant filter.
- `TenantGuard.capture` and the `leak_across_tenants` matcher now work when the mode is `:off`.

## [0.1.0] - 2026-11-26

### Added
- `QueryInspector`: flags SELECT, UPDATE, DELETE and INSERT statements on tenant tables that are missing a tenant filter.
- Runtime guard with `:raise`, `:log` and `:off` modes, wired to `sql.active_record` via `TenantGuard.install!`.
- `TenantGuard.without_guard` for intentional cross-tenant code (thread-local).
- RSpec matcher: `expect { ... }.not_to leak_across_tenants`.
