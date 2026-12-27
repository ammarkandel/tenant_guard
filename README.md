# TenantLeaks

[![CI](https://github.com/ammarkandel/tenant_leaks/actions/workflows/ci.yml/badge.svg)](https://github.com/ammarkandel/tenant_leaks/actions/workflows/ci.yml)

**Stops a Rails query that forgets the tenant, before it runs.**

When all your customers share the same tables, one missing `where(tenant_id: ...)` shows one
customer another customer's data:

```ruby
Contact.where(phone: params[:phone]).first      # whose contact is this?
Message.where(status: "failed").delete_all      # deletes every tenant's messages
account.contacts.or(Contact.where(vip: true))   # the OR lets everyone's VIPs in
```

TenantLeaks reads the SQL that ActiveRecord is about to run. In your tests it raises, and in
development it logs a warning with the line to fix:

```
Query on contacts is not scoped by tenant_id: SELECT "contacts".* FROM "contacts" WHERE "contacts"."phone" = $1
  at app/controllers/contacts_controller.rb:12
```

## Install

```ruby
# Gemfile
gem "tenant_leaks", group: %i[development test]
```

That is all it needs if your column is `tenant_id`. It finds the tables that have that column
by itself. For another column, or to change a setting:

```bash
bin/rails generate tenant_leaks:install
```

```ruby
TenantLeaks.configure do |config|
  config.tenant_column  = :account_id
  config.current_tenant = -> { Current.account }
end
```

## What it catches

- Reads, updates and deletes with no tenant filter, including raw SQL
- A filter that an `OR` can bypass
- Leaks inside subqueries, CTEs, `UNION`s and `INSERT ... SELECT`
- Records created without a tenant
- `user.messages` when users are shared between tenants
- Queries for the **wrong** tenant, when `current_tenant` is set

## What it leaves alone

- `record.save`, `record.reload` and `record.destroy` on a record you already loaded
- Associations of a loaded record: `contact.messages`, `message.contact`, `includes(:messages)`
- Joins through a foreign key to a table that is already scoped
- Tables without the tenant column

## In your tests

Every query in the test environment is checked, so your current tests already look for leaks.
You can also check one piece of code on its own:

```ruby
# RSpec: require "tenant_leaks/rspec"
expect { ContactSearch.new(account, "ahmed").results.to_a }.not_to leak_across_tenants

# Minitest: require "tenant_leaks/minitest"
assert_no_tenant_leaks { ContactSearch.new(account, "ahmed").results.to_a }
```

## Code that is cross-tenant on purpose

```ruby
TenantLeaks.allow_cross_tenant do
  Contact.group(:tenant_id).count
end
```

## Settings

| Setting | Default | Purpose |
|---|---|---|
| `tenant_column` | `:tenant_id` | The column that says which tenant a row belongs to |
| `tenant_tables` | found in the schema | Guard only these tables |
| `ignored_tables` | `[]` | Tables that are shared on purpose |
| `current_tenant` | none | Callable that returns the current tenant or its id. With acts_as_tenant it is set for you |
| `trusted_columns` | `[]` | Foreign keys that are safe to filter by alone, such as `conversation_id` |
| `strict_joins` | `false` | Require a tenant filter on every joined table |
| `ignored_paths` | `[]` | Skip leaks from these files while you fix an existing app |
| `on_leak` | none | Callable that receives each violation, for example to send it to your error tracker |
| `mode` | by environment | `:raise` in test, `:log` in development, `:off` elsewhere |

## Adding it to an existing app

Start with `config.mode = :log` in the test environment too, run your test suite, and fix what
it reports. Then switch back to `:raise`.

## Limits

- It checks the queries that run. Code that no test and no click reaches is not checked.
- `contact.messages.where(...)` filters by `contact_id` only, so it is reported. Add the column
  to `trusted_columns` if your app only uses ids of records it already checked.
- A shared owner is recognised by name: `user_id` means the `users` table. A key such as
  `author_id` that points at `users` is not recognised.
- It reads the SQL that ActiveRecord writes, and most raw SQL, but it is not a full SQL parser.
- It covers tenants that share tables. A schema or database per tenant is not covered.
- It helps you find leaks. It does not prove that there are none.

## Development

```bash
bundle install
bundle exec rspec
bundle exec rubocop
```

## License

Released under the [MIT License](LICENSE.txt).
