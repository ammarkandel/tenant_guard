# frozen_string_literal: true

require_relative "tenant_guard/version"
require_relative "tenant_guard/errors"
require_relative "tenant_guard/configuration"
require_relative "tenant_guard/violation"
require_relative "tenant_guard/sql_text"
require_relative "tenant_guard/query_inspector"
require_relative "tenant_guard/guard"

# TenantGuard catches SQL queries that touch tenant-scoped tables
# without filtering by the tenant column, before they leak data
# from one tenant to another.
module TenantGuard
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
    def check(sql, name: nil)
      Guard.check(sql, name: name)
    end

    # Runs the block without guarding, for intentional cross-tenant code
    # such as admin reports or data migrations.
    def without_guard(&)
      Guard.without_guard(&)
    end

    # Runs the block and returns every violation raised by queries inside it,
    # without raising or logging. Used by the RSpec matcher.
    def capture(&)
      Guard.capture(&)
    end

    # Subscribes to ActiveRecord SQL notifications. Call it from an
    # initializer (for example in development and test environments).
    def install!
      Guard.install!
    end
  end
end
