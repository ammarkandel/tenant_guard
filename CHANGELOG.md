# Changelog

## [0.2.0] - Unreleased

First release as `tenant_leaks`. The project was called `tenant_guard` before.

### Changed
- Renamed the gem to `tenant_leaks` and the module to `TenantLeaks`.
- `UnscopedQueryError` is now `LeakError`, and `without_guard` is now `allow_cross_tenant`.
- Unsafe queries are stopped before they reach the database, so an unscoped `delete_all` deletes nothing.
- Everyday code no longer raises: saving or destroying a loaded record, loading its associations,
  `includes`, and foreign key joins to a table that is already scoped. Set `strict_joins` to
  require a tenant filter on every joined table.
- SQL is read into tokens instead of matched with patterns.

### Added
- Tenant tables are detected from the schema.
- Rails integration: starts by itself, plus `rails generate tenant_leaks:install`.
- `current_tenant`: reports queries that filter by a different tenant than the current one.
- Every report names the line of app code that ran the query.
- `on_leak`, `trusted_columns` and `ignored_paths` settings.
- Minitest assertion `assert_no_tenant_leaks`.

### Fixed
- A tenant filter combined with `OR` no longer counts.
- `UPDATE ... SET tenant_id = ...` no longer counts as a filter.
- Subqueries, CTEs, `UNION` branches, `FROM a, b` lists and `INSERT ... SELECT` are checked one by one.
- Inserts that set the tenant to `NULL` are reported.
- Comment markers inside strings, dollar-quoted strings and `FOR UPDATE` are read correctly.
- `capture` and `leak_across_tenants` work when the mode is `:off`.

## [0.1.0] - 2026-11-26

Released on GitHub only, as `tenant_guard`.
