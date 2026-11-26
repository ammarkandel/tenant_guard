# frozen_string_literal: true

module TenantGuard
  # Describes one unsafe query: which tables were touched without
  # a tenant filter, and the SQL that did it.
  class Violation
    attr_reader :sql, :tables, :tenant_column

    def initialize(sql:, tables:, tenant_column:)
      @sql           = sql
      @tables        = tables
      @tenant_column = tenant_column
    end

    def message
      "Query on #{tables.join(', ')} is not scoped by #{tenant_column}: #{sql.strip}"
    end

    def to_s
      message
    end
  end
end
