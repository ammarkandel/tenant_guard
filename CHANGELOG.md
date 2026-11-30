# Changelog

## [Unreleased]

### Fixed
- A tenant filter combined with `OR` (`tenant_id = 1 OR id = 5`) no longer counts as scoped.
- `INSERT ... SELECT` now checks the tenant tables it reads from, not only the target column list.
- Every table in a comma-separated `FROM a, b` list is checked, not only the first.
- Statements wrapped in parentheses, as in `UNION` queries, are checked.
- `--` inside a string literal is no longer read as a comment; dollar-quoted strings are ignored.
- The `leak_across_tenants` matcher works even when the guard mode is `:off`.
- Matcher failure message reads "1 query was not" instead of "1 were not".

## [0.1.0] - 2026-11-26

### Added
- `QueryInspector`: flags SELECT, UPDATE, DELETE and INSERT statements on tenant tables that are missing a tenant filter.
- Runtime guard with `:raise`, `:log` and `:off` modes, wired to `sql.active_record` via `TenantGuard.install!`.
- `TenantGuard.without_guard` for intentional cross-tenant code (thread-local).
- RSpec matcher: `expect { ... }.not_to leak_across_tenants`.
