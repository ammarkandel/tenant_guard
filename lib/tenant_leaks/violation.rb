# frozen_string_literal: true

module TenantLeaks
  # Describes one unsafe query: the tables, the SQL, and the line of app
  # code that ran it.
  class Violation
    attr_reader :sql, :tables, :tenant_column, :filters, :used_tenant, :current_tenant
    attr_accessor :location

    def initialize(sql:, tables:, tenant_column:, filters: [], used_tenant: nil, current_tenant: nil)
      @sql            = sql
      @tables         = tables
      @tenant_column  = tenant_column
      @filters        = filters
      @used_tenant    = used_tenant
      @current_tenant = current_tenant
    end

    # True when the query is scoped, but to a tenant other than the current one.
    def wrong_tenant?
      !used_tenant.nil?
    end

    def message
      text = "Query on #{tables.join(', ')} #{problem}: #{sql.strip}"
      location ? "#{text}\n  at #{location}" : text
    end

    def to_s
      message
    end

    private

    def problem
      return "is not scoped by #{tenant_column}" unless wrong_tenant?

      "uses #{tenant_column} #{used_tenant}, but the current tenant is #{current_tenant}"
    end
  end
end
