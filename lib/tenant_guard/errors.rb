# frozen_string_literal: true

module TenantGuard
  class Error < StandardError; end

  # Raised in :raise mode when a query touches a tenant table unscoped.
  class UnscopedQueryError < Error
    attr_reader :violation

    def initialize(violation)
      @violation = violation
      super(violation.message)
    end
  end

  class ConfigurationError < Error; end
end
