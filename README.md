# TenantGuard

[![CI](https://github.com/ammarkandel/tenant_guard/actions/workflows/ci.yml/badge.svg)](https://github.com/ammarkandel/tenant_guard/actions/workflows/ci.yml)

**Catch cross-tenant data leaks in multi-tenant Rails apps before your customers do.**

In a row-based multi-tenant app, every tenant shares the same tables, and one forgotten
`where(tenant_id: ...)` is enough to show one customer another customer's data:

```ruby
Contact.where(phone: params[:phone]).first     # whose contact is this?
Message.where(status: "failed").update_all(...) # every tenant's messages
Contact.unscoped.find(params[:id])             # default scope bypassed
```

TenantGuard watches the SQL your app runs. When a query touches a tenant table without
filtering by the tenant column, it raises, logs, or fails your spec, with the exact SQL that leaked.

## Installation

```ruby
# Gemfile
gem "tenant_guard", group: %i[development test]
```

## Usage

### 1. Configure

```ruby
# config/initializers/tenant_guard.rb
if Rails.env.development? || Rails.env.test?
  TenantGuard.configure do |config|
    config.tenant_column  = :tenant_id                # or :account_id
    config.tenant_tables  = %w[contacts messages conversations]
    config.ignored_tables = %w[]                      # tables that are shared on purpose
    config.mode           = Rails.env.test? ? :raise : :log  # :raise, :log or :off
  end

  TenantGuard.install!
end
```

### 2. Catch leaks at runtime

With `install!`, every `sql.active_record` query is checked:

```ruby
Contact.where(phone: "0100").to_a
# => TenantGuard::UnscopedQueryError:
#    Query on contacts is not scoped by tenant_id: SELECT "contacts".* FROM "contacts" WHERE "contacts"."phone" = $1
```

Code that is cross-tenant on purpose (admin reports, data migrations) opts out explicitly:

```ruby
TenantGuard.without_guard do
  Contact.group(:tenant_id).count
end
```

`without_guard` is thread-local, so it never switches the guard off for other requests or jobs.

### 3. Assert isolation in RSpec

```ruby
# spec/rails_helper.rb
require "tenant_guard/rspec"
```

```ruby
it "only searches the current tenant's contacts" do
  expect { ContactSearch.new(tenant, "ahmed").results.to_a }.not_to leak_across_tenants
end
```

When it fails, the message lists every unscoped query:

```
expected every query to be scoped by tenant, but 1 query was not:
  - Query on contacts is not scoped by tenant_id: SELECT "contacts".* FROM "contacts" WHERE ...
```

## What counts as scoped

| Statement | Safe when |
|-----------|-----------|
| `SELECT`, `UPDATE`, `DELETE` | every tenant table (or its alias) has `tenant_id = ...` or `tenant_id IN (...)` |
| `INSERT` | the column list includes `tenant_id` |
| `INSERT ... SELECT` | the column list includes `tenant_id` and every tenant table in the `SELECT` is filtered |
| `BEGIN`, `SAVEPOINT`, DDL, schema queries | always ignored |

`tenant_id != 1` or `tenant_id > 0` does **not** count: those still read across tenants.
A filter inside an `OR` does not count either: `tenant_id = 1 OR id = 5` reads row 5 of every
tenant. Keep the tenant filter outside the `OR`: `tenant_id = 1 AND (id = 5 OR id = 6)`.
A `JOIN` on a tenant table needs its own filter, for example
`ON messages.tenant_id = contacts.tenant_id`.

## How it works

TenantGuard is a heuristic SQL scanner tuned for the SQL that ActiveRecord generates, not a
full SQL parser. It strips comments and string literals, finds the tables a statement touches,
and checks that each tenant table is filtered by the tenant column.

Known limits in 0.1:

- Subqueries are checked as part of the whole statement, not one by one.
- An `OR` whose branches each repeat the tenant filter is still flagged. ActiveRecord's `.or`
  already moves shared conditions outside the `OR`, so this mostly affects raw SQL.
- The check runs when ActiveRecord reports the query, after it ran. In `:raise` mode an
  unscoped `UPDATE` or `DELETE` has already hit the database, so use it in development and
  test, where test transactions roll the change back.
- Raw SQL with unusual formatting may produce false positives. Use `ignored_tables` or
  `without_guard` for those spots.
- Schema-based tenancy (ros-apartment) isolates data in a different way and is not covered yet.

## Roadmap

- [x] Runtime query guard (`:raise`, `:log`, `:off`)
- [x] RSpec matcher `leak_across_tenants`
- [ ] Adapter for acts_as_tenant: read tenant tables and column automatically
- [ ] Adapter for ros-apartment (schema-based tenancy)
- [ ] Static scanner: find `unscoped`, `update_all` and raw SQL on tenant models
- [ ] Cross-tenant test matrix: create data for two tenants and assert each sees only its own

## Development

```bash
bundle install
bundle exec rspec
bundle exec rubocop
```

## License

Released under the [MIT License](LICENSE.txt).
