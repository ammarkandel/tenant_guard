# frozen_string_literal: true

module TenantLeaks
  # A RuntimeError, because ActiveRecord turns any other error raised around
  # a query into ActiveRecord::StatementInvalid.
  class Error < RuntimeError; end

  # Raised in :raise mode when a query is not limited to the current tenant.
  class LeakError < Error
    attr_reader :violation

    def initialize(violation)
      @violation = violation
      super(violation.message)
    end
  end

  class ConfigurationError < Error; end
end
