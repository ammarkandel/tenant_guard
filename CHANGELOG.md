# Changelog

## [Unreleased]

## [0.1.0] - 2026-11-26

### Added
- `QueryInspector`: flags SELECT, UPDATE, DELETE and INSERT statements on tenant tables that are missing a tenant filter.
- Runtime guard with `:raise`, `:log` and `:off` modes, wired to `sql.active_record` via `TenantGuard.install!`.
- `TenantGuard.without_guard` for intentional cross-tenant code (thread-local).
- RSpec matcher: `expect { ... }.not_to leak_across_tenants`.
