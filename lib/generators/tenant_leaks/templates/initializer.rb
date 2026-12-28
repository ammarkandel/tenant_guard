# frozen_string_literal: true

if defined?(TenantLeaks)
  TenantLeaks.configure do |config|
    # The column that says which tenant a row belongs to.
    config.tenant_column = :tenant_id

    # Every table with that column is guarded. Tables shared on purpose:
    # config.ignored_tables = %w[plans]

    # Also report queries that filter by a tenant other than the current one:
    # config.current_tenant = -> { Current.account }

    # Foreign keys that are safe to filter by on their own:
    # config.trusted_columns = %w[conversation_id]

    # The default is :raise in test, :log in development and :off elsewhere.
    # config.mode = :log
  end
end
