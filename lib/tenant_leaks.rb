# frozen_string_literal: true

require "strscan"

require_relative "tenant_leaks/version"
require_relative "tenant_leaks/errors"
require_relative "tenant_leaks/configuration"
require_relative "tenant_leaks/violation"
require_relative "tenant_leaks/sql/lexer"
require_relative "tenant_leaks/sql/conditions"
require_relative "tenant_leaks/sql/table_list"
require_relative "tenant_leaks/sql/insert"
require_relative "tenant_leaks/sql/parser"
require_relative "tenant_leaks/block_scope"
require_relative "tenant_leaks/query_inspector"
require_relative "tenant_leaks/call_site"
require_relative "tenant_leaks/guard"

# TenantLeaks catches SQL queries that touch tenant tables without
# filtering by the tenant column, before they leak data from one tenant
# to another.
module TenantLeaks
  class << self
    def configuration
      @configuration ||= Configuration.new
    end

    def configure
      yield configuration
    end

    def reset_configuration!
      @configuration = Configuration.new
    end

    # Inspects a single SQL statement and reacts according to the
    # configured mode. Returns the violation, or nil when the query is safe.
    def check(sql, **options)
      Guard.check(sql, **options)
    end

    # Runs the block without checks, for code that is cross-tenant on
    # purpose, such as admin reports or data migrations.
    def allow_cross_tenant(&)
      Guard.allow_cross_tenant(&)
    end

    # Runs the block and returns every violation raised by queries inside it,
    # without raising or logging. Used by the test helpers.
    def capture(&)
      Guard.capture(&)
    end

    # Starts watching ActiveRecord. In Rails this happens by itself.
    def install!
      Guard.install!
    end
  end
end

require_relative "tenant_leaks/railtie" if defined?(Rails::Railtie)
